import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
enum AgentResources {
    static let templates: [JSONValue] = [
        [
            "uriTemplate": "upshot://recordings/{id}",
            "name": "recording",
            "title": "Recording project",
            "description": "Full Studio edit document, timeline, and settings for one recording.",
            "mimeType": "application/json",
        ],
        [
            "uriTemplate": "upshot://captures/{id}",
            "name": "capture",
            "title": "Capture metadata",
            "description": "Metadata and file path for a screenshot or recording in Upshot history.",
            "mimeType": "application/json",
        ],
    ]

    static func list() -> [JSONValue] {
        var resources: [JSONValue] = [
            [
                "uri": "upshot://guide",
                "name": "editing-guide",
                "title": "Upshot Editing Guide",
                "description": "Allowed enum values, item schemas, export options, and background presets for Studio editing.",
                "mimeType": "text/plain",
            ],
            [
                "uri": "upshot://status",
                "name": "status",
                "title": "Upshot Status",
                "description": "Current app version, socket, recording state, export folder, and library counts.",
                "mimeType": "application/json",
            ],
        ]
        let sessions = RecordingSessionStore.allSessions()
            .sorted {
                ($0.loadProjectMetadata()?.lastOpenedAt ?? $0.loadCaptureManifest()?.createdAt ?? .distantPast)
                    > ($1.loadProjectMetadata()?.lastOpenedAt ?? $1.loadCaptureManifest()?.createdAt ?? .distantPast)
            }
            .prefix(20)
        for session in sessions {
            let id = AgentProjects.id(for: session)
            let name = session.displayName
            resources.append([
                "uri": .string("upshot://recordings/\(id)"),
                "name": .string(id),
                "title": .string(name),
                "description": "Upshot recording project JSON.",
                "mimeType": "application/json",
            ])
        }
        return resources
    }

    static func read(uri: String) async throws -> [JSONValue] {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "upshot://guide" {
            let guideText = AgentEditingGuide.text + "\n" + RecordingExportAgentGuide.text
            return [[
                "uri": .string(trimmed),
                "mimeType": "text/plain",
                "text": .string(guideText),
            ]]
        }
        if trimmed == "upshot://status" {
            return [[
                "uri": .string(trimmed),
                "mimeType": "application/json",
                "text": .string(statusPayload().prettyString),
            ]]
        }
        if trimmed.hasPrefix("upshot://recordings/") {
            let id = String(trimmed.dropFirst("upshot://recordings/".count))
            guard !id.isEmpty else {
                throw AgentToolError.message("Missing recording id in URI.")
            }
            let model = try await AgentProjects.shared.model(for: id)
            let payload = try AgentTools.recordingSummary(model)
            return [[
                "uri": .string(trimmed),
                "mimeType": "application/json",
                "text": .string(payload.prettyString),
            ]]
        }
        if trimmed.hasPrefix("upshot://captures/") {
            let id = String(trimmed.dropFirst("upshot://captures/".count))
            guard !id.isEmpty else {
                throw AgentToolError.message("Missing capture id in URI.")
            }
            let item = try findCapture(identifier: id)
            return [[
                "uri": .string(trimmed),
                "mimeType": "application/json",
                "text": .string(captureSummary(for: item).prettyString),
            ]]
        }
        throw AgentToolError.message("Unknown resource URI: \(trimmed)")
    }

    static func statusPayload() -> JSONValue {
        let manager = ScreenRecordingManager.shared
        let recordingState: String = switch manager.state {
        case .idle: "idle"
        case .starting: "starting"
        case .recording: "recording"
        case .paused: "paused"
        case .finishing: "finishing"
        }
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        let bundleID = Bundle.main.bundleIdentifier ?? "co.chrisyork.upshot"
        let cliStatus = CLISymlinkManager.status()
        let cliStateString: String
        let cliPath: JSONValue
        switch cliStatus {
        case .installed(let url, _, let matches):
            cliStateString = matches ? "installed" : "installed_other_build"
            cliPath = .string(url.path)
        case .notInstalled(let url):
            cliStateString = "not_installed"
            cliPath = .string(url.path)
        case .occupied(let url, _):
            cliStateString = "occupied"
            cliPath = .string(url.path)
        }

        ScreenshotHistoryStore.shared.reload()
        let items = ScreenshotHistoryStore.shared.items
        let screenshotCount = items.filter { !$0.isVideo }.count
        let recordingCount = RecordingSessionStore.allSessions().count

        var recording: [String: JSONValue] = [
            "state": .string(recordingState),
            "isActive": .bool(manager.isActive),
            "elapsedSeconds": .number((manager.elapsedTime * 100).rounded() / 100),
        ]
        if let activeURL = manager.activeSessionDirectoryURL {
            recording["sessionPath"] = .string(activeURL.path)
        }

        return [
            "appVersion": .string(appVersion),
            "buildNumber": .string(buildNumber),
            "bundleIdentifier": .string(bundleID),
            "isDevelopmentBuild": .bool(DevelopmentCaptureMarker.isDevelopmentBuild),
            "socketPath": .string(AgentSocket.url.path),
            "agentServerEnabled": .bool(UpshotPreferences.agentServerEnabled),
            "serverRunning": .bool(AgentServer.shared.isRunning),
            "exportDirectory": .string(UpshotPreferences.exportDirectory.path),
            "configFile": .string(UpshotPreferences.configurationFileURL.path),
            "cli": [
                "status": .string(cliStateString),
                "path": cliPath,
            ],
            "recording": .object(recording),
            "library": [
                "screenshots": .number(Double(screenshotCount)),
                "recordings": .number(Double(recordingCount)),
            ],
        ]
    }

    static func parseFlexibleDate(_ raw: String?) -> Date? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let lower = trimmed.lowercased()
        if let last = lower.last, let magnitude = Double(lower.dropLast()), magnitude > 0 {
            let multiplier: TimeInterval? = switch last {
            case "m": 60
            case "h": 3600
            case "d": 86400
            case "w": 604800
            default: nil
            }
            if let multiplier {
                return Date().addingTimeInterval(-magnitude * multiplier)
            }
        }
        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoWithFrac.date(from: trimmed) { return date }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: trimmed) { return date }
        let dateOnly = DateFormatter()
        dateOnly.locale = Locale(identifier: "en_US_POSIX")
        dateOnly.dateFormat = "yyyy-MM-dd"
        if let date = dateOnly.date(from: trimmed) { return date }
        return nil
    }

    static func searchCaptures(
        query: String? = nil,
        kind: String? = nil,
        app: String? = nil,
        domain: String? = nil,
        repo: String? = nil,
        branch: String? = nil,
        category: String? = nil,
        since: String? = nil,
        until: String? = nil,
        hasURL: Bool? = nil,
        includeOCR: Bool = false,
        limit: Int = 20
    ) async -> [JSONValue] {
        await CaptureSearchCoordinator.syncNow()
        let searchQuery = CaptureSearchQuery(
            query: query,
            kind: kind,
            app: app,
            domain: domain,
            repo: repo,
            branch: branch,
            category: category,
            since: parseFlexibleDate(since),
            until: parseFlexibleDate(until),
            hasURL: hasURL,
            limit: limit
        )
        let hits = await CaptureSearchDatabase.shared.search(searchQuery)
        return hits.map { $0.jsonValue(includeOCR: includeOCR) }
    }

    static func similarCaptures(identifier: String, kind: String?, limit: Int) async throws -> JSONValue {
        await CaptureLibraryIndex.shared.ensureLoaded()
        let target = try findCapture(identifier: identifier)
        let targetLibraryID: String = if let session = target.recordingSession {
            "recording:\(session.directoryURL.standardizedFileURL.path)"
        } else {
            target.id.uuidString
        }

        let records = CaptureSearchCoordinator.snapshotRecords()
        let normalizedKind = (kind ?? "all").lowercased()
        let candidates = records.filter { rec in
            guard rec.libraryID != targetLibraryID else { return false }
            switch normalizedKind {
            case "screenshot", "screenshots", "image", "images":
                return rec.kind == "screenshot"
            case "recording", "recordings", "video", "videos":
                return rec.kind == "recording"
            default:
                return true
            }
        }
        let clampedLimit = max(1, min(limit, 50))
        let similarIDs = await CaptureLibraryIndex.shared.similar(
            to: targetLibraryID,
            among: candidates.map(\.libraryID),
            limit: clampedLimit
        )
        let byLibraryID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.libraryID, $0) })
        let matches: [JSONValue] = similarIDs.compactMap { id in
            byLibraryID[id].map { CaptureSearchHit(record: $0, score: nil, snippet: nil).jsonValue() }
        }
        return [
            "target": captureSummary(for: target),
            "matches": .array(matches),
            "count": .number(Double(matches.count)),
        ]
    }

    static func libraryPayload(
        mode: String,
        kind: String?,
        query: String?,
        app: String? = nil,
        domain: String? = nil,
        repo: String? = nil,
        branch: String? = nil,
        category: String? = nil,
        since: String? = nil,
        until: String? = nil,
        hasURL: Bool? = nil,
        limit: Int
    ) async -> JSONValue {
        let items = await searchCaptures(
            query: query,
            kind: kind,
            app: app,
            domain: domain,
            repo: repo,
            branch: branch,
            category: category,
            since: since,
            until: until,
            hasURL: hasURL,
            includeOCR: false,
            limit: mode == "latest" ? 1 : limit
        )
        if mode == "latest" {
            guard let first = items.first else {
                return ["item": .null, "count": 0]
            }
            return [
                "item": first,
                "path": first["path"] ?? .null,
                "id": first["id"] ?? .null,
                "kind": first["kind"] ?? .null,
                "count": 1,
            ]
        }
        return [
            "captures": .array(items),
            "count": .number(Double(items.count)),
        ]
    }

    static func listCaptures(kind: String?, query: String?, limit: Int) -> [JSONValue] {
        ScreenshotHistoryStore.shared.reload()
        let normalizedKind = (kind ?? "all").lowercased()
        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let clampedLimit = max(1, min(limit, 200))

        let filtered = ScreenshotHistoryStore.shared.items.filter { item in
            switch normalizedKind {
            case "screenshot", "screenshots", "image", "images":
                guard !item.isVideo else { return false }
            case "recording", "recordings", "video", "videos":
                guard item.isVideo else { return false }
            default:
                break
            }
            guard !trimmedQuery.isEmpty else { return true }
            let fields = [
                item.displayName,
                item.fileName,
                item.source?.appName,
                item.source?.windowTitle,
                item.recordingSession.map { AgentProjects.id(for: $0) },
            ].compactMap { $0 }
            return fields.contains { $0.localizedCaseInsensitiveContains(trimmedQuery) }
        }

        return filtered.prefix(clampedLimit).map(captureSummary(for:))
    }

    static func findCapture(identifier: String) throws -> ScreenshotHistoryItem {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        ScreenshotHistoryStore.shared.reload()
        let items = ScreenshotHistoryStore.shared.items
        if trimmed == "latest" {
            guard let first = items.first else { throw AgentToolError.message("No captures exist in history.") }
            return first
        }
        if trimmed == "latest_screenshot" {
            guard let first = items.first(where: { !$0.isVideo }) else { throw AgentToolError.message("No screenshots exist in history.") }
            return first
        }
        if trimmed == "latest_recording" {
            guard let first = items.first(where: { $0.isVideo }) else { throw AgentToolError.message("No recordings exist in history.") }
            return first
        }
        if let uuid = UUID(uuidString: trimmed),
           let match = items.first(where: { $0.id == uuid }) {
            return match
        }
        let expandedPath = (trimmed as NSString).expandingTildeInPath
        if let match = items.first(where: {
            $0.fileName == trimmed
                || $0.url.path == expandedPath
                || $0.editorURL.path == expandedPath
                || ($0.recordingSession.map { AgentProjects.id(for: $0) } == trimmed)
        }) {
            return match
        }
        throw AgentToolError.message("No capture found for \"\(trimmed)\". Call list_captures to see available captures.")
    }

    static func captureSummary(for item: ScreenshotHistoryItem) -> JSONValue {
        let iso = ISO8601DateFormatter()
        var obj: [String: JSONValue] = [
            "id": .string(item.id.uuidString),
            "kind": .string(item.isVideo ? "recording" : "screenshot"),
            "name": .string(item.displayName ?? item.fileName),
            "fileName": .string(item.fileName),
            "path": .string(item.url.path),
            "width": .number(Double(item.pixelWidth)),
            "height": .number(Double(item.pixelHeight)),
            "createdAt": .string(iso.string(from: item.createdAt)),
            "updatedAt": .string(iso.string(from: item.updatedAt)),
            "hasEdits": .bool(item.hasEdits),
        ]
        if let duration = item.duration {
            obj["durationSeconds"] = .number((duration * 100).rounded() / 100)
        }
        if let cloudURL = item.cloudURL {
            obj["cloudURL"] = .string(cloudURL)
        }
        if let session = item.recordingSession {
            obj["recordingId"] = .string(AgentProjects.id(for: session))
            obj["packagePath"] = .string(session.directoryURL.path)
        }
        if let source = item.source {
            var src: [String: JSONValue] = [:]
            if !source.appName.isEmpty { src["appName"] = .string(source.appName) }
            if let bundle = source.bundleIdentifier { src["bundleIdentifier"] = .string(bundle) }
            if let title = source.windowTitle { src["windowTitle"] = .string(title) }
            if let url = source.url { src["url"] = .string(url) }
            if let domain = source.domain { src["domain"] = .string(domain) }
            if let doc = source.documentPath { src["documentPath"] = .string(doc) }
            if let repo = source.repoName { src["repoName"] = .string(repo) }
            if let root = source.repoRoot { src["repoRoot"] = .string(root) }
            if let branch = source.gitBranch { src["gitBranch"] = .string(branch) }
            if !src.isEmpty { obj["source"] = .object(src) }
        }
        let libraryID: String = if let session = item.recordingSession {
            "recording:\(session.directoryURL.standardizedFileURL.path)"
        } else {
            item.id.uuidString
        }
        if let analysis = CaptureLibraryIndex.shared.analyses[libraryID] {
            if let category = analysis.category { obj["category"] = .string(category.rawValue) }
            if let title = analysis.title { obj["aiTitle"] = .string(title) }
            if !analysis.keywords.isEmpty { obj["keywords"] = .array(analysis.keywords.map { .string($0) }) }
            if let platform = analysis.platform { obj["platform"] = .string(platform.rawValue) }
            if let interfaceKind = analysis.interfaceKind { obj["interfaceKind"] = .string(interfaceKind.rawValue) }
            if let visualDescription = analysis.visualDescription { obj["visualDescription"] = .string(visualDescription) }
            if let appearance = analysis.appearance { obj["appearance"] = .string(appearance.rawValue) }
            if !analysis.colors.isEmpty {
                obj["colors"] = .array(analysis.colors.map { color in
                    .object(["hex": .string(color.hex), "name": .string(color.name), "share": .number(color.share)])
                })
            }
            if !analysis.imageLabels.isEmpty { obj["imageLabels"] = .array(analysis.imageLabels.map { .string($0) }) }
        }
        return .object(obj)
    }

    static func encodedImageJPEG(at url: URL, maxSize: Int) throws -> (Data, CGSize) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw AgentToolError.message("Could not open image at \(url.path).")
        }
        let clampedMax = max(160, min(maxSize, 3840))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: clampedMax,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw AgentToolError.message("Could not decode image at \(url.path).")
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
            throw AgentToolError.message("Could not encode JPEG preview.")
        }
        return (data, CGSize(width: cgImage.width, height: cgImage.height))
    }
}
