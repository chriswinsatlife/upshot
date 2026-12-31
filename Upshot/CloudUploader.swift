//
//  CloudUploader.swift
//  Upshot
//
//  Uploads screenshots to R2 via the Upshot Cloud worker.
//
//  Flow:
//  1. PUT /api/upload for small files, multipart requests for large files
//  2. Worker streams the body or parts directly to R2 via binding
//  3. Worker creates the D1 metadata row, returns the shareable short URL
//
//  The user only needs a worker URL and upload token - no S3 credentials.
//

import AppKit
import AVFoundation
@preconcurrency import CoreMedia
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

struct CloudUploadResult: Sendable {
    let id: String
    let url: String
    let filename: String
    let size: Int
    var acceptsNotes = false
    var previewURL: URL?
    var notesWereSaved: Bool?
}

@MainActor
@Observable
final class CloudUploader: NSObject {
    static let shared = CloudUploader()
    private var notesWorkerURL: String?
    private var workerAcceptsNotes = false
    var acceptsNotes: Bool {
        workerAcceptsNotes && notesWorkerURL == CloudCredentialStore.shared.workerURL
    }
    private(set) var uploadedPreviewURLs: [UUID: URL] = [:]

    /// Upload progress keyed by preview item ID.
    private(set) var uploadProgress: [UUID: Double] = [:]

    /// Set of item IDs currently uploading.
    private(set) var uploadingItems: Set<UUID> = []

    /// Completed upload URLs keyed by preview item ID.
    private(set) var uploadedURLs: [UUID: String] = [:]

    /// Set of item IDs whose upload failed (cleared after shake animation).
    private(set) var failedItemIDs: Set<UUID> = []

    /// Active upload tasks keyed by item ID (for cancellation).
    private var activeTasks: [UUID: Task<CloudUploadResult, any Error>] = [:]

    private override init() {
        super.init()
    }

    var isConfigured: Bool {
        CloudCredentialStore.shared.isConfigured
    }

    func upload(
        itemID: UUID,
        fileURL: URL,
        title: String? = nil,
        socialEnabled: Bool = true,
        password: String? = nil,
        notes: String? = nil,
        exportConfiguration: RecordingStudioExporter.Configuration? = nil,
        renderedDocument: RecordingEditDocument? = nil,
        onExportProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> CloudUploadResult {
        guard isConfigured else { throw CloudUploadError.notConfigured }
        guard activeTasks[itemID] == nil else { throw CloudUploadError.alreadyUploading }
        let creds = CloudCredentialStore.shared.snapshot()
        let dockProgressID = DockExportProgressCoordinator.shared.start()
        uploadingItems.insert(itemID)
        uploadProgress[itemID] = 0
        failedItemIDs.remove(itemID)
        AppLog.event("recording", "cloud_upload_started", fields: ["growing": String(exportConfiguration != nil)])
        let uploadTask = Task { [self] () throws -> CloudUploadResult in
            var destination = fileURL
            let directory = fileURL.deletingLastPathComponent()
            let session = RecordingSession.isSessionDirectory(directory)
                ? RecordingSession(directoryURL: directory) : nil
            var pinnedMovie: URL?
            defer { if let pinnedMovie { try? FileManager.default.removeItem(at: pinnedMovie) } }
            var configuration = exportConfiguration
            let document = renderedDocument ?? session?.effectiveEditDocument()
            if configuration == nil, let session {
                let exportOptions = RecordingExportOptionStore.load(from: session.directoryURL)
                let exportAppearance = RecordingExportAppearanceStore.load(from: session.directoryURL)
                let requiresRendering = session.hasCamera || session.loadCaptureManifest()?.pointerSynthesized == true
                    || document != nil || exportOptions != nil || exportAppearance != nil
                if !requiresRendering {
                    destination = session.screenURL
                } else if exportOptions == nil, exportAppearance == nil,
                          document?.exportSettings?.playsInBrowsers == true,
                          let existing = session.freshFinalURL(matching: document),
                          existing.pathExtension == VideoExportContainer.mp4.fileExtension,
                          let pinned = Self.pinMovie(existing) {
                    pinnedMovie = pinned
                    destination = existing
                } else {
                    configuration = try await RecordingSessionRenderer.makeConfiguration(for: session)
                }
            }
            let renders = configuration != nil
            let report: @Sendable (Double) -> Void = { [weak self] value in
                Task { @MainActor [weak self] in
                    self?.uploadProgress[itemID] = value
                    DockExportProgressCoordinator.shared.update(dockProgressID, progress: renders ? 0.5 + value * 0.5 : value)
                }
            }
            var result: CloudUploadResult
            if var configuration {
                configuration.deliveryOptions.format = .video
                let projectSettings = configuration.exportSettings
                configuration.exportSettings = try projectSettings.playableInBrowsers(sourceSize: configuration.outputSourceSize)
                let matchesProjectSettings = configuration.exportSettings == projectSettings
                let dimensions = RecordingStudioExporter.encodedDimensions(for: try RecordingStudioExporter.outputSize(
                    source: configuration.outputSourceSize, settings: configuration.exportSettings
                ))
                let source = GrowingCloudUploadSource()
                configuration.growingUploadSource = source
                let container = configuration.exportSettings.effectiveContainer
                let filename = destination.deletingPathExtension().lastPathComponent + "." + container.fileExtension
                let contentType = mimeTypeForFile(URL(fileURLWithPath: filename))
                let duration = configuration.clipTimeline.duration
                let pendingDestination = destination
                async let uploading = Self.streamUpload(
                    fileURL: pendingDestination, filename: filename, contentType: contentType,
                    mediaType: "video", width: dimensions.width, height: dimensions.height,
                    duration: duration, title: title, socialEnabled: socialEnabled, password: password,
                    creds: creds, progress: report, growingSource: source
                )
                var temporaryURL: URL?
                defer {
                    if let temporaryURL { try? FileManager.default.removeItem(at: temporaryURL) }
                }
                do {
                    let rendered = try await RecordingStudioExporter().export(configuration) { value in
                        onExportProgress?(value)
                        Task { @MainActor in
                            DockExportProgressCoordinator.shared.update(dockProgressID, progress: value * 0.5)
                        }
                    }
                    onExportProgress?(1)
                    temporaryURL = rendered
                    try Task.checkCancellation()
                    source.finished(rendered)
                    result = try await uploading
                    if let session, matchesProjectSettings, let pinned = Self.pinMovie(rendered) {
                        pinnedMovie = pinned
                        try session.installFinalVideo(movingFrom: rendered, renderedFrom: document)
                    }
                    scheduleSidecarUpload(
                        uploadID: result.id, fileURL: pinnedMovie ?? rendered, session: session,
                        document: document, timeline: configuration.clipTimeline,
                        includesNarration: RecordingHandoff.includesNarration(
                            replaced: configuration.audioReplacementURL != nil,
                            volume: configuration.audioVolume, removeAudio: configuration.exportSettings.removeAudio
                        ),
                        title: title, creds: creds, removeFileAfterUpload: true
                    )
                    pinnedMovie = nil
                    temporaryURL = nil
                } catch {
                    source.failed(error)
                    throw error
                }
            } else {
                let movieSource = pinnedMovie ?? destination
                let mimeType = mimeTypeForFile(destination)
                let isVideo = mimeType.hasPrefix("video/")
                let metadata = isVideo ? await videoDimensions(at: movieSource) : (dimensions: nil, duration: nil)
                let dimensions = isVideo ? metadata.dimensions : imageDimensions(at: destination)
                let strippedUploadURL = isVideo ? nil : ScreenshotMetadataWriter.stripPrivateMetadataCopy(of: destination)
                if !isVideo, strippedUploadURL == nil {
                    throw CloudUploadError.metadataRemovalFailed
                }
                let convertedVideoURL = isVideo ? try await BrowserPlayableVideoFile.temporaryConversion(of: movieSource) : nil
                defer {
                    for temporaryURL in [strippedUploadURL, convertedVideoURL].compactMap(\.self) {
                        try? FileManager.default.removeItem(at: temporaryURL)
                    }
                }
                let filename = convertedVideoURL == nil
                    ? destination.lastPathComponent
                    : destination.deletingPathExtension().lastPathComponent + "." + VideoExportContainer.mp4.fileExtension
                result = try await Self.streamUpload(
                    fileURL: strippedUploadURL ?? convertedVideoURL ?? movieSource, filename: filename,
                    contentType: convertedVideoURL == nil ? mimeType : "video/mp4",
                    mediaType: isVideo ? "video" : "image", width: dimensions?.width, height: dimensions?.height,
                    duration: metadata.duration, title: title, socialEnabled: socialEnabled, password: password,
                    creds: creds, progress: report
                )
                if isVideo {
                    scheduleSidecarUpload(
                        uploadID: result.id, fileURL: movieSource, session: session,
                        document: document, timeline: document?.clips.map(RecordingClipTimeline.init(segments:)),
                        includesNarration: RecordingHandoff.includesNarration(
                            replaced: document?.replacementAudioFileName != nil,
                            volume: document?.audioVolume ?? 1, removeAudio: document?.exportSettings?.removeAudio ?? false
                        ),
                        title: title, creds: creds, removeFileAfterUpload: pinnedMovie != nil
                    )
                    pinnedMovie = nil
                }
            }
            try Task.checkCancellation()
            let currentCredentials = CloudCredentialStore.shared.snapshot()
            guard currentCredentials.workerURL == creds.workerURL, currentCredentials.uploadToken == creds.uploadToken else {
                throw CancellationError()
            }
            if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                do {
                    guard result.acceptsNotes else { throw CloudUploadError.notesUnsupported }
                    try await Self.uploadNotes(String(notes.prefix(2000)), uploadID: result.id, creds: creds)
                    result.notesWereSaved = true
                } catch {
                    try Task.checkCancellation()
                    result.notesWereSaved = false
                    AppLog.event("recording", "cloud_share_notes_failed", fields: ["error": AppLog.error(error)])
                }
            }
            return result
        }
        activeTasks[itemID] = uploadTask
        let credentialWatch = Task { @MainActor in
            while !Task.isCancelled {
                let current = CloudCredentialStore.shared.snapshot()
                if current.workerURL != creds.workerURL || current.uploadToken != creds.uploadToken {
                    uploadTask.cancel()
                    return
                }
                do { try await Task.sleep(for: .milliseconds(250)) }
                catch { return }
            }
        }
        defer {
            credentialWatch.cancel()
            DockExportProgressCoordinator.shared.finish(dockProgressID)
            activeTasks.removeValue(forKey: itemID)
            uploadingItems.remove(itemID)
            uploadProgress.removeValue(forKey: itemID)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await uploadTask.value
            } onCancel: {
                uploadTask.cancel()
            }
            try Task.checkCancellation()
            uploadedURLs[itemID] = result.url
            workerAcceptsNotes = result.acceptsNotes
            notesWorkerURL = creds.workerURL
            uploadedPreviewURLs[itemID] = result.previewURL
            AppLog.event("recording", "cloud_upload_completed", fields: ["bytes": String(result.size)])
            return result
        } catch {
            if !Task.isCancelled, !(error is CancellationError) { failedItemIDs.insert(itemID) }
            AppLog.event("recording", "cloud_upload_failed", fields: ["error": AppLog.error(error)])
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }

    nonisolated private static func uploadNotes(_ notes: String, uploadID: String, creds: CloudCredentials) async throws {
        guard let url = URL(string: "\(normalizeWorkerURL(creds.workerURL))/api/assets/\(uploadID)") else {
            throw CloudUploadError.invalidURL
        }
        let boundary = "upshot-\(UUID().uuidString)"
        let body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"notes\"\r\n\r\n\(notes)\r\n--\(boundary)--\r\n".utf8)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("Bearer \(creds.uploadToken.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (_, response) = try await URLSession.shared.upload(for: request, from: body)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CloudUploadError.invalidResponse }
        AppLog.event("recording", "cloud_share_notes_uploaded")
    }

    // A later export replaces the cached movie by name. Hold the uploaded
    // version until its poster, sound and optional summary have all finished.
    private static func pinMovie(_ movie: URL) -> URL? {
        let pin = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(movie.pathExtension)
        do {
            try FileManager.default.linkItem(at: movie, to: pin)
            return pin
        } catch {
            AppLog.event("capture", "cloud_video_cache_skipped", fields: ["error": AppLog.error(error)])
            return nil
        }
    }

    private func scheduleSidecarUpload(
        uploadID: String, fileURL: URL, session: RecordingSession?,
        document: RecordingEditDocument?, timeline: RecordingClipTimeline?, includesNarration: Bool,
        title: String?, creds: CloudCredentials, removeFileAfterUpload: Bool = false
    ) {
        let createdAt = session?.loadCaptureManifest()?.createdAt
            ?? ScreenshotHistoryStore.shared.items.first {
                $0.url.standardizedFileURL == fileURL.standardizedFileURL
            }?.createdAt
            ?? Date()
        let summaryConfiguration = SummarySettingsStore.shared.configuration.flatMap { $0.isComplete ? $0 : nil }
        Task.detached(priority: .utility) {
            defer { if removeFileAfterUpload { try? FileManager.default.removeItem(at: fileURL) } }
            let narration = CloudSidecarUploader.Narration(
                document: document, timeline: timeline, includesNarration: includesNarration
            )
            await CloudSidecarUploader.uploadVideoSidecars(
                uploadID: uploadID,
                uploadedFileURL: fileURL,
                narration: narration,
                createdAt: createdAt,
                customTitle: title,
                creds: creds
            )
            if let summaryConfiguration {
                await RecordingSummaryUploader.uploadSummary(
                    uploadID: uploadID,
                    uploadedFileURL: fileURL,
                    narration: narration,
                    configuration: summaryConfiguration,
                    creds: creds
                )
            }
        }
    }

    func cancelUpload(for itemID: UUID) {
        activeTasks[itemID]?.cancel()
        uploadingItems.remove(itemID)
        uploadProgress.removeValue(forKey: itemID)
    }

    func clearUploadState(for itemID: UUID) {
        uploadingItems.remove(itemID)
        uploadProgress.removeValue(forKey: itemID)
        uploadedURLs.removeValue(forKey: itemID)
        uploadedPreviewURLs.removeValue(forKey: itemID)
        failedItemIDs.remove(itemID)
    }

    func clearFailed(for itemID: UUID) {
        failedItemIDs.remove(itemID)
    }

    // MARK: - Delete

    /// Deletes an upload from the cloud entirely: R2 files (main file, poster,
    /// transcript, storyboard) plus its D1 row and comments/likes/view events.
    /// Irreversible - the share link 404s immediately after.
    func deleteFromCloud(uploadID: String) async throws {
        let creds = CloudCredentialStore.shared.snapshot()
        guard creds.isConfigured else {
            throw CloudUploadError.notConfigured
        }
        try await Self.performDelete(uploadID: uploadID, creds: creds)
    }

    func ownerAddress(for link: URL) async -> URL {
        let creds = CloudCredentialStore.shared.snapshot()
        guard creds.isConfigured,
              let worker = URL(string: Self.normalizeWorkerURL(creds.workerURL)),
              worker.host() == link.host(), worker.port == link.port,
              var components = URLComponents(url: worker.appendingPathComponent("api/owner"), resolvingAgainstBaseURL: false) else {
            return link
        }
        components.queryItems = [URLQueryItem(name: "next", value: link.path())]
        guard let address = components.url else { return link }
        var request = URLRequest(url: address)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("Bearer \(creds.uploadToken.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = object["url"] as? String,
              let url = URL(string: value) else {
            return link
        }
        return url
    }

    nonisolated private static func performDelete(uploadID: String, creds: CloudCredentials) async throws {
        let workerBase = normalizeWorkerURL(creds.workerURL)
        let token = creds.uploadToken.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: "\(workerBase)/api/upload/\(uploadID)") else {
            throw CloudUploadError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.timeoutInterval = 30
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (responseData, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw CloudUploadError.invalidResponse
        }

        guard http.statusCode == 200 else {
            let body = String(data: responseData, encoding: .utf8) ?? ""
            throw CloudUploadError.serverError(http.statusCode, body)
        }
    }

    // MARK: - Streaming Upload

    /// Uses PUT /api/upload for small files and bounded multipart requests for large files.
    /// Metadata (filename, dimensions, etc.) is passed via headers so the
    /// Worker can stream the body directly to R2 without buffering.
    nonisolated private static func streamUpload(
        fileURL: URL,
        filename: String,
        contentType: String,
        mediaType: String,
        width: Int?,
        height: Int?,
        duration: Double?,
        title: String?,
        socialEnabled: Bool,
        password: String?,
        creds: CloudCredentials,
        progress: (@Sendable (Double) -> Void)?,
        growingSource: GrowingCloudUploadSource? = nil
    ) async throws -> CloudUploadResult {
        let workerBase = normalizeWorkerURL(creds.workerURL)
        let token = creds.uploadToken.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: "\(workerBase)/api/upload") else {
            throw CloudUploadError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 300
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(filename, forHTTPHeaderField: "X-Filename")
        request.setValue(mediaType, forHTTPHeaderField: "X-Media-Type")

        if let width { request.setValue(String(width), forHTTPHeaderField: "X-Width") }
        if let height { request.setValue(String(height), forHTTPHeaderField: "X-Height") }
        if let duration { request.setValue(String(duration), forHTTPHeaderField: "X-Duration") }
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? title
            request.setValue(encoded, forHTTPHeaderField: "X-Title")
        }
        request.setValue(socialEnabled ? "true" : "false", forHTTPHeaderField: "X-Social-Enabled")

        if let password {
            guard url.scheme?.lowercased() == "https" || ["localhost", "127.0.0.1", "[::1]"].contains(url.host?.lowercased() ?? "") else {
                throw CloudUploadError.privateShareRequiresHTTPS
            }
            // This is a generated per-upload secret, never a user-chosen password.
            let verifier = SHA256.hash(data: Data(password.utf8)).map { String(format: "%02x", $0) }.joined()
            request.setValue(verifier, forHTTPHeaderField: "X-Access-Hash")
        }

        let progressDelegate = UploadProgressDelegate { sent, expected in
            guard expected > 0 else { return }
            progress?(min(1, Double(sent) / Double(expected)))
        }

        let responseData: Data
        let response: URLResponse
        let size = growingSource == nil ? (try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) : 0
        if password != nil || growingSource != nil || size >= 90 * 1024 * 1024 {
            (responseData, response) = try await MultipartCloudUpload.upload(
                fileURL: fileURL, request: request, progress: progress, growingSource: growingSource
            )
        } else {
            let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
            (responseData, response) = try await URLSession.shared.upload(
                for: request, from: data, delegate: progressDelegate
            )
        }

        guard let http = response as? HTTPURLResponse else {
            throw CloudUploadError.invalidResponse
        }

        guard http.statusCode == 201 else {
            let body = String(data: responseData, encoding: .utf8) ?? ""
            throw CloudUploadError.serverError(http.statusCode, body)
        }

        let json = try JSONSerialization.jsonObject(with: responseData) as? [String: Any]
        guard let id = json?["id"] as? String,
              let shareURL = json?["url"] as? String,
              let name = json?["filename"] as? String,
              let fileSize = json?["size"] as? Int else {
            throw CloudUploadError.invalidResponse
        }

        progress?(1)
        return CloudUploadResult(id: id, url: shareURL, filename: name, size: fileSize, acceptsNotes: json?["acceptsNotes"] as? Bool ?? false, previewURL: (json?["previewURL"] as? String).flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil })
    }

    // MARK: - Helpers

    nonisolated private static func normalizeWorkerURL(_ raw: String) -> String {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.lowercased().hasPrefix("http") ? trimmed : "https://\(trimmed)"
    }

    private func mimeTypeForFile(_ url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "heic": return "image/heic"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "mov": return "video/quicktime"
        case "mp4", "m4v": return "video/mp4"
        case "mkv": return "video/x-matroska"
        case "webm": return "video/webm"
        default: return "application/octet-stream"
        }
    }

    private func imageDimensions(at url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (width, height)
    }

    nonisolated private func videoDimensions(at url: URL) async -> (dimensions: (width: Int, height: Int)?, duration: Double?) {
        let asset = AVURLAsset(url: url)
        var dims: (width: Int, height: Int)?
        var dur: Double?

        if let track = try? await asset.loadTracks(withMediaType: .video).first {
            let size = try? await track.load(.naturalSize)
            let transform = try? await track.load(.preferredTransform)
            if let size, let transform {
                let transformed = size.applying(transform)
                dims = (width: Int(abs(transformed.width)), height: Int(abs(transformed.height)))
            } else if let size {
                dims = (width: Int(size.width), height: Int(size.height))
            }
        }

        if let loadedDuration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(loadedDuration)
            if seconds.isFinite, seconds > 0 {
                dur = seconds
            }
        }

        return (dimensions: dims, duration: dur)
    }
}

// MARK: - Upload Progress Delegate

private final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let onProgress: @Sendable (Int64, Int64) -> Void

    init(onProgress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        onProgress(totalBytesSent, totalBytesExpectedToSend)
    }
}

// MARK: - Errors

enum CloudUploadError: LocalizedError {
    case privateShareRequiresHTTPS
    case notesUnsupported
    case alreadyUploading
    case notConfigured
    case invalidURL
    case networkError(Error)
    case serverError(Int, String)
    case invalidResponse
    case metadataRemovalFailed

    var errorDescription: String? {
        switch self {
        case .privateShareRequiresHTTPS:
            "Private sharing requires a secure HTTPS worker URL."
        case .metadataRemovalFailed:
            "Upshot could not remove the capture's app, website, and repository metadata, so the image was not uploaded."
        case .notesUnsupported:
            "The Upshot Cloud Worker does not accept share notes."
        case .alreadyUploading:
            "This recording is already uploading."
        case .notConfigured:
            "Cloud upload is not configured. Set your worker URL and upload token in Settings."
        case .invalidURL:
            "Invalid worker URL."
        case .networkError(let error):
            "Network error: \(error.localizedDescription)"
        case .serverError(let code, let body):
            "Server error (\(code)): \(body)"
        case .invalidResponse:
            "Invalid response from server."
        }
    }
}
