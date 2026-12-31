//
//  CloudSidecarUploader.swift
//  Upshot
//
//  After a video reaches the cloud worker, this ships the assets that
//  turn its share page into a Loom-style viewer: a poster frame, a human
//  title, the transcript, and the sound. Transcript times are remapped from the
//  session's source timeline onto the uploaded cut when the exported
//  (edited) movie is what went up.
//
//  Sidecars are best-effort: the share link already works without them,
//  so failures are logged and swallowed.
//

import AVFoundation
import AppKit
import Foundation

nonisolated enum CloudSidecarUploader {
    // A provider must never re-transcribe captions that were removed or
    // corrected, or revive narration the user silenced or replaced.
    enum Narration {
        case omitted
        case transcribeMovie
        case captions(RecordingHandoff)

        init(document: RecordingEditDocument?, timeline: RecordingClipTimeline?, includesNarration: Bool) {
            guard includesNarration, timeline?.segments.allSatisfy(\.muted) != true else {
                self = .omitted
                return
            }
            guard let cues = document?.subtitleCues else {
                self = document?.subtitleWords?.isEmpty == false ? .omitted : .transcribeMovie
                return
            }
            guard let timeline, let handoff = RecordingHandoff(
                cues: cues, words: document?.subtitleWords ?? [], timeline: timeline
            ) else {
                self = .omitted
                return
            }
            self = .captions(handoff)
        }
    }

    static func uploadVideoSidecars(
        uploadID: String,
        uploadedFileURL: URL,
        narration: Narration,
        createdAt: Date,
        customTitle: String? = nil,
        creds: CloudCredentials
    ) async {
        var fields: [(name: String, value: String)] = []
        var files: [(name: String, filename: String, contentType: String, data: Data)] = []

        let trimmedCustomTitle = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        var title = trimmedCustomTitle?.isEmpty == false ? trimmedCustomTitle : nil

        if let poster = await posterFrame(for: uploadedFileURL) {
            files.append(("poster", "poster.jpg", "image/jpeg", poster))
        }

        if let storyboard = await storyboard(for: uploadedFileURL) {
            files.append(("storyboard", "storyboard.jpg", "image/jpeg", storyboard.imageData))
            fields.append(("storyboard_meta", storyboard.metaJSON))
        }

        if case .captions(let handoff) = narration,
           let encoded = try? JSONEncoder().encode(handoff.transcript) {
            fields.append(("transcript", String(decoding: encoded, as: UTF8.self)))
            fields.append(("summary", handoff.summary))
            if let chapters = try? JSONEncoder().encode(handoff.chapters) {
                fields.append(("chapters", String(decoding: chapters, as: UTF8.self)))
            }
            title = title ?? handoff.title
        }
        fields.append(("title", title ?? defaultTitle(for: createdAt)))

        do {
            try await postAssets(
                uploadID: uploadID,
                fields: fields,
                files: files,
                creds: creds
            )
            if let sound = await sound(for: uploadedFileURL) {
                try await postAssets(uploadID: uploadID, fields: [], files: [("audio", "audio.m4a", "audio/mp4", sound)], creds: creds)
            }
        } catch {
            AppLog.event("capture", "sidecar_upload_failed", fields: ["error": AppLog.error(error)])
        }
    }

    // MARK: - Title

    /// "Screen Recording - Jul 17 at 9:46 PM": what the share page shows
    /// instead of a timestamped filename.
    private static func defaultTitle(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d 'at' h:mm a"
        return "Screen Recording - \(formatter.string(from: date))"
    }

    // MARK: - Poster

    /// A frame from just past the start (the very first frame is often a
    /// blank desktop), sized for link previews.
    private static func posterFrame(for videoURL: URL) async -> Data? {
        let asset = AVURLAsset(url: videoURL)
        guard let duration = try? await asset.load(.duration).seconds,
              duration.isFinite, duration > 0 else {
            return nil
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1600, height: 1600)
        let time = CMTime(seconds: min(0.5, duration / 2), preferredTimescale: 600)

        guard let image = try? await generator.image(at: time).image else {
            return nil
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        return bitmap.representation(
            using: .jpeg,
            properties: [.compressionFactor: 0.82]
        )
    }

    // MARK: - Sound

    private static let maximumSoundBytes = 90 * 1024 * 1024

    private static func sound(for videoURL: URL) async -> Data? {
        let asset = AVURLAsset(url: videoURL)
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty,
              let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            return nil
        }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: destination) }
        do {
            try await export.export(to: destination, as: .m4a)
            let data = try Data(contentsOf: destination, options: .mappedIfSafe)
            return data.count <= maximumSoundBytes ? data : nil
        } catch {
            AppLog.event("capture", "sidecar_sound_failed", fields: ["error": AppLog.error(error)])
            return nil
        }
    }

    // MARK: - Storyboard

    private struct Storyboard {
        let imageData: Data
        let metaJSON: String
    }

    private struct StoryboardMeta: Encodable {
        let tileWidth: Int
        let tileHeight: Int
        let columns: Int
        let interval: Double
        let count: Int
    }

    private static let storyboardTileWidth = 160
    private static let maximumStoryboardTiles = 100

    /// Sprite sheet for the share page's hover-scrub preview: one tile
    /// per interval, laid out in a near-square grid so the JPEG stays
    /// compact. The worker turns the grid metadata into a thumbnails
    /// WebVTT for the player.
    private static func storyboard(for videoURL: URL) async -> Storyboard? {
        let asset = AVURLAsset(url: videoURL)
        guard let duration = try? await asset.load(.duration).seconds,
              duration.isFinite, duration >= 2 else {
            return nil
        }

        let interval = max(1, (duration / Double(maximumStoryboardTiles)).rounded(.up))
        let count = max(1, Int((duration / interval).rounded(.up)))
        let columns = Int(Double(count).squareRoot().rounded(.up))
        let rows = Int((Double(count) / Double(columns)).rounded(.up))

        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let naturalSize = try? await track.load(.naturalSize),
              naturalSize.width > 0, naturalSize.height > 0 else {
            return nil
        }
        let tileWidth = storyboardTileWidth
        var tileHeight = Int((CGFloat(tileWidth) * naturalSize.height / naturalSize.width).rounded())
        tileHeight += tileHeight % 2
        guard tileHeight > 0 else { return nil }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: tileWidth * 2, height: tileHeight * 2)
        generator.requestedTimeToleranceBefore = CMTime(seconds: interval / 4, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: interval / 4, preferredTimescale: 600)

        // A tile shows the frame from just inside its interval, so the
        // preview matches where a click would land.
        let times = (0..<count).map { index in
            CMTime(
                seconds: min(duration - 0.05, Double(index) * interval + min(0.5, interval / 2)),
                preferredTimescale: 600
            )
        }

        guard let context = CGContext(
            data: nil,
            width: tileWidth * columns,
            height: tileHeight * rows,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: tileWidth * columns, height: tileHeight * rows))

        var index = 0
        for await result in generator.images(for: times) {
            guard let image = try? result.image else {
                index += 1
                continue
            }
            let column = index % columns
            let row = index / columns
            // CGContext's origin is bottom-left; the sprite grid is
            // addressed top-left, so rows flip.
            let rect = CGRect(
                x: column * tileWidth,
                y: (rows - 1 - row) * tileHeight,
                width: tileWidth,
                height: tileHeight
            )
            context.draw(image, in: rect)
            index += 1
        }

        guard let sprite = context.makeImage() else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: sprite)
        guard let imageData = bitmap.representation(
            using: .jpeg,
            properties: [.compressionFactor: 0.7]
        ) else {
            return nil
        }

        let meta = StoryboardMeta(
            tileWidth: tileWidth,
            tileHeight: tileHeight,
            columns: columns,
            interval: interval,
            count: count
        )
        guard let metaData = try? JSONEncoder().encode(meta) else { return nil }
        return Storyboard(
            imageData: imageData,
            metaJSON: String(decoding: metaData, as: UTF8.self)
        )
    }

    // MARK: - Multipart POST

    @discardableResult
    static func postAssets(
        uploadID: String,
        fields: [(name: String, value: String)],
        files: [(name: String, filename: String, contentType: String, data: Data)],
        creds: CloudCredentials
    ) async throws -> [String] {
        guard !fields.isEmpty || !files.isEmpty else { return [] }

        let workerBase = creds.workerURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let base = workerBase.lowercased().hasPrefix("http") ? workerBase : "https://\(workerBase)"
        guard let url = URL(string: "\(base)/api/assets/\(uploadID)") else {
            throw CloudUploadError.invalidURL
        }

        let boundary = "upshot-\(UUID().uuidString)"
        var body = Data()
        func appendLine(_ string: String) {
            body.append(Data(string.utf8))
            body.append(Data("\r\n".utf8))
        }
        for field in fields {
            appendLine("--\(boundary)")
            appendLine("Content-Disposition: form-data; name=\"\(field.name)\"")
            appendLine("")
            appendLine(field.value)
        }
        for file in files {
            appendLine("--\(boundary)")
            appendLine(
                "Content-Disposition: form-data; name=\"\(file.name)\"; filename=\"\(file.filename)\""
            )
            appendLine("Content-Type: \(file.contentType)")
            appendLine("")
            body.append(file.data)
            appendLine("")
        }
        appendLine("--\(boundary)--")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        let token = creds.uploadToken.trimmingCharacters(in: .whitespacesAndNewlines)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )

        let (responseData, response) = try await URLSession.shared.upload(for: request, from: body)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let bodyText = String(data: responseData, encoding: .utf8) ?? ""
            throw CloudUploadError.serverError(
                (response as? HTTPURLResponse)?.statusCode ?? 0,
                bodyText
            )
        }
        return ((try? JSONSerialization.jsonObject(with: responseData)) as? [String: Any])?["stored"] as? [String] ?? []
    }
}
