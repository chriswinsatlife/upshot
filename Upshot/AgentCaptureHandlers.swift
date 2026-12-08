import AppKit
import Foundation
import ScreenCaptureKit

@MainActor
extension AgentTools {
    static func getStatus(_ arguments: AgentArguments) -> [JSONValue] {
        [json(AgentResources.statusPayload())]
    }

    static func listCaptures(_ arguments: AgentArguments) async -> [JSONValue] {
        let kind = arguments.optionalString("kind")
        let query = arguments.optionalString("query")
        let app = arguments.optionalString("app")
        let domain = arguments.optionalString("domain")
        let repo = arguments.optionalString("repo")
        let branch = arguments.optionalString("branch")
        let category = arguments.optionalString("category")
        let since = arguments.optionalString("since")
        let until = arguments.optionalString("until")
        let hasURL = arguments.raw["has_url"]?.boolValue
        let limit = arguments.raw["limit"]?.intValue ?? 20
        let payload = await AgentResources.libraryPayload(
            mode: "list",
            kind: kind,
            query: query,
            app: app,
            domain: domain,
            repo: repo,
            branch: branch,
            category: category,
            since: since,
            until: until,
            hasURL: hasURL,
            limit: limit
        )
        return [json(payload)]
    }

    static func searchCaptures(_ arguments: AgentArguments) async -> [JSONValue] {
        let items = await AgentResources.searchCaptures(
            query: arguments.optionalString("query"),
            kind: arguments.optionalString("kind"),
            app: arguments.optionalString("app"),
            domain: arguments.optionalString("domain"),
            repo: arguments.optionalString("repo"),
            branch: arguments.optionalString("branch"),
            category: arguments.optionalString("category"),
            since: arguments.optionalString("since"),
            until: arguments.optionalString("until"),
            hasURL: arguments.raw["has_url"]?.boolValue,
            includeOCR: arguments.bool("include_ocr", default: false),
            limit: arguments.raw["limit"]?.intValue ?? 20
        )
        return [json(["captures": .array(items), "count": .number(Double(items.count))])]
    }

    static func findSimilarCaptures(_ arguments: AgentArguments) async throws -> [JSONValue] {
        let identifier = arguments.optionalString("capture") ?? "latest_screenshot"
        let kind = arguments.optionalString("kind")
        let limit = arguments.raw["limit"]?.intValue ?? 10
        return [json(try await AgentResources.similarCaptures(identifier: identifier, kind: kind, limit: limit))]
    }

    static func syncMarkdownIndex(_ arguments: AgentArguments) async throws -> [JSONValue] {
        await CaptureSearchCoordinator.syncNow()
        let records = CaptureSearchCoordinator.snapshotRecords()
        let directory: URL
        if let custom = arguments.optionalString("output_directory"), !custom.isEmpty {
            directory = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            directory = CaptureMarkdownMirror.defaultDirectory
        }
        let summary = try CaptureMarkdownMirror.sync(records: records, to: directory)
        return [json(summary.jsonValue)]
    }

    static func getCapture(_ arguments: AgentArguments) async throws -> [JSONValue] {
        let identifier = try arguments.string("capture")
        let includeImage = arguments.bool("include_image", default: true)
        let includeOCR = arguments.bool("include_ocr", default: false)
        let includeMetadata = arguments.bool("include_metadata", default: false)
        let maxSize = arguments.raw["max_size"]?.intValue ?? 1280

        await CaptureLibraryIndex.shared.ensureLoaded()
        let item = try AgentResources.findCapture(identifier: identifier)
        var summary = AgentResources.captureSummary(for: item).objectValue ?? [:]
        var content: [JSONValue] = []

        if !item.isVideo {
            if includeImage {
                let (data, size) = try AgentResources.encodedImageJPEG(at: item.url, maxSize: maxSize)
                content.append(image(data, mimeType: "image/jpeg"))
                summary["previewWidth"] = .number(Double(Int(size.width)))
                summary["previewHeight"] = .number(Double(Int(size.height)))
            }
            if includeOCR {
                if let cached = CaptureLibraryIndex.shared.analyses[item.id.uuidString]?.text, !cached.isEmpty {
                    summary["ocrText"] = .string(cached)
                } else {
                    let recognized = try await ImageTextRecognizer.recognizeCaptureText(at: item.url)
                    summary["ocrText"] = .string(recognized)
                }
            }
            if includeMetadata {
                summary["fileMetadata"] = ScreenshotMetadataWriter.read(at: item.url)
            }
        }
        content.append(json(.object(summary)))
        return content
    }

    static func captureScreen(_ arguments: AgentArguments) async throws -> [JSONValue] {
        let mode = (arguments.optionalString("mode") ?? "fullscreen").lowercased()
        let displaySelector = arguments.optionalString("display")
        let windowSelector = arguments.optionalString("window")
        let appSelector = arguments.optionalString("app")
        let rectString = arguments.optionalString("rect")
        let delay = arguments.raw["delay"]?.intValue ?? 0
        let outputPath = arguments.optionalString("output_path")
        let overwrite = arguments.bool("overwrite", default: false)
        let includeImage = arguments.bool("include_image", default: true)
        let includeOCR = arguments.bool("include_ocr", default: mode == "text")
        let maxSize = arguments.raw["max_size"]?.intValue ?? 1280
        let showOverlay = arguments.bool("show_overlay", default: false)

        guard (0...3600).contains(delay) else {
            throw AgentToolError.message("delay must be between 0 and 3600 seconds.")
        }

        if mode == "text", displaySelector == nil, windowSelector == nil, appSelector == nil, rectString == nil {
            let textResult = try await AutomationActions.perform(.textCapture, parameters: [:])
            guard let recognized = textResult["text"]?.stringValue else {
                throw AgentToolError.message("No text was recognized.")
            }
            var payload: [String: JSONValue] = ["mode": "text", "text": .string(recognized)]
            if let outputPath {
                let destination = try validatedOutputURL(outputPath, requiredExtension: nil, overwrite: overwrite)
                try Data(recognized.utf8).write(to: destination, options: overwrite ? .atomic : .withoutOverwriting)
                payload["path"] = .string(destination.path)
            }
            return [json(.object(payload))]
        }

        let capturedURL: URL?
        switch mode {
        case "fullscreen":
            let content = try await AutomationTargetResolver.availableContent()
            let display = try AutomationTargetResolver.resolveDisplay(displaySelector, from: content.displays)
            capturedURL = await CaptureCoordinator.shared.captureFullscreenAwaiting(
                displayID: display.displayID,
                delaySeconds: delay,
                presentsPreview: showOverlay
            )
        case "window":
            if windowSelector != nil || appSelector != nil {
                let content = try await AutomationTargetResolver.availableContent()
                let window = try AutomationTargetResolver.resolveWindow(
                    windowSelector: windowSelector,
                    appSelector: appSelector,
                    from: content.windows
                )
                capturedURL = try await CaptureCoordinator.shared.captureWindowAwaiting(
                    window,
                    includeShadow: UpshotPreferences.captureWindowShadow,
                    delaySeconds: delay,
                    presentsPreview: showOverlay
                )
            } else {
                capturedURL = await CaptureCoordinator.shared.captureWindowAwaiting()
            }
        case "area":
            if let rectString {
                let quartzRect = try AutomationTargetResolver.parseQuartzRect(rectString)
                let explicitDisplay: SCDisplay?
                if let displaySelector {
                    let content = try await AutomationTargetResolver.availableContent()
                    explicitDisplay = try AutomationTargetResolver.resolveDisplay(displaySelector, from: content.displays)
                } else {
                    explicitDisplay = nil
                }
                let appKitRect = AutomationTargetResolver.appKitRect(quartzRect: quartzRect, display: explicitDisplay)
                capturedURL = try await CaptureCoordinator.shared.captureRectAwaiting(
                    appKitRect: appKitRect,
                    delaySeconds: delay,
                    presentsPreview: showOverlay
                )
            } else {
                capturedURL = await CaptureCoordinator.shared.captureAreaAwaiting(
                    delaySeconds: delay,
                    presentsPreview: showOverlay
                )
            }
        case "text":
            let content = try await AutomationTargetResolver.availableContent()
            if windowSelector != nil || appSelector != nil {
                let window = try AutomationTargetResolver.resolveWindow(
                    windowSelector: windowSelector,
                    appSelector: appSelector,
                    from: content.windows
                )
                capturedURL = try await CaptureCoordinator.shared.captureWindowAwaiting(
                    window,
                    includeShadow: false,
                    delaySeconds: delay,
                    presentsPreview: showOverlay
                )
            } else if let rectString {
                let quartzRect = try AutomationTargetResolver.parseQuartzRect(rectString)
                let explicitDisplay = try displaySelector.map { try AutomationTargetResolver.resolveDisplay($0, from: content.displays) }
                let appKitRect = AutomationTargetResolver.appKitRect(quartzRect: quartzRect, display: explicitDisplay)
                capturedURL = try await CaptureCoordinator.shared.captureRectAwaiting(
                    appKitRect: appKitRect,
                    delaySeconds: delay,
                    presentsPreview: showOverlay
                )
            } else {
                let display = try AutomationTargetResolver.resolveDisplay(displaySelector, from: content.displays)
                capturedURL = await CaptureCoordinator.shared.captureFullscreenAwaiting(
                    displayID: display.displayID,
                    delaySeconds: delay,
                    presentsPreview: showOverlay
                )
            }
        default:
            throw AgentToolError.message("Unknown capture mode \"\(mode)\". Use fullscreen, window, area, or text.")
        }

        guard let capturedURL else {
            throw AgentToolError.message("The capture was cancelled or failed.")
        }

        var finalPath = capturedURL.path
        if let outputPath, mode != "text" {
            let destination = try validatedOutputURL(outputPath, requiredExtension: "png", overwrite: overwrite)
            if overwrite, FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: capturedURL, to: destination)
            if let metadataPayload = ScreenshotFileActions.fileMetadataPayload(forHistoryFile: capturedURL) {
                await Task.detached(priority: .userInitiated) {
                    ScreenshotMetadataWriter.write(metadataPayload, to: destination)
                }.value
            }
            finalPath = destination.path
        }

        var payload: [String: JSONValue] = [
            "mode": .string(mode),
            "path": .string(finalPath),
            "historyPath": .string(capturedURL.path),
        ]
        var content: [JSONValue] = []

        if includeImage, mode != "text" {
            let (data, size) = try AgentResources.encodedImageJPEG(at: capturedURL, maxSize: maxSize)
            content.append(image(data, mimeType: "image/jpeg"))
            payload["previewWidth"] = .number(Double(Int(size.width)))
            payload["previewHeight"] = .number(Double(Int(size.height)))
        }
        if includeOCR {
            let recognized = try await ImageTextRecognizer.recognizeCaptureText(at: capturedURL)
            payload["text"] = .string(recognized)
            if let outputPath, mode == "text" {
                let destination = try validatedOutputURL(outputPath, requiredExtension: nil, overwrite: overwrite)
                try Data(recognized.utf8).write(to: destination, options: overwrite ? .atomic : .withoutOverwriting)
                payload["path"] = .string(destination.path)
            }
        }
        content.append(json(.object(payload)))
        return content
    }

    static func startRecording(_ arguments: AgentArguments) async throws -> [JSONValue] {
        let manager = ScreenRecordingManager.shared
        guard !manager.isActive else {
            throw AgentToolError.message("A recording is already active.")
        }
        let countdown = arguments.raw["countdown"]?.intValue ?? 0
        guard (0...3600).contains(countdown) else {
            throw AgentToolError.message("countdown must be between 0 and 3600 seconds.")
        }
        let source = try await AutomationTargetResolver.recordingSource(
            displaySelector: arguments.optionalString("display"),
            windowSelector: arguments.optionalString("window"),
            appSelector: arguments.optionalString("app"),
            rectString: arguments.optionalString("rect")
        )
        guard !manager.isActive else {
            throw AgentToolError.message("A recording is already active.")
        }
        manager.startRecording(source: source, countdownSeconds: countdown)
        guard await manager.waitForRecordingStart() else {
            throw AgentToolError.message(manager.errorMessage ?? "Recording did not start.")
        }
        var payload: [String: JSONValue] = [
            "status": "recording",
            "countdownSeconds": .number(Double(countdown)),
        ]
        if let activeURL = manager.activeSessionDirectoryURL {
            payload["sessionPath"] = .string(activeURL.path)
        }
        return [json(.object(payload))]
    }

    static func stopRecording(_ arguments: AgentArguments) async throws -> [JSONValue] {
        let manager = ScreenRecordingManager.shared
        guard manager.state == .recording || manager.state == .paused || manager.state == .finishing else {
            throw AgentToolError.message("No active recording to stop.")
        }
        let wait = arguments.bool("wait", default: true)
        if !wait {
            manager.stopRecording()
            return [json(["status": "stopping"])]
        }
        let session = try await manager.stopRecordingAndWait()
        let id = AgentProjects.id(for: session)
        let manifest = session.loadCaptureManifest()
        var payload: [String: JSONValue] = [
            "status": "finished",
            "recording": .string(id),
            "name": .string(session.displayName),
            "path": .string(session.directoryURL.path),
        ]
        if let manifest {
            payload["durationSeconds"] = seconds(manifest.duration)
            payload["width"] = .number(Double(manifest.pixelWidth))
            payload["height"] = .number(Double(manifest.pixelHeight))
        }
        return [json(.object(payload))]
    }

    private static func validatedOutputURL(_ raw: String, requiredExtension: String?, overwrite: Bool) throws -> URL {
        let expanded = (raw as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        guard url.path.hasPrefix("/") else {
            throw AgentToolError.message("output_path must be an absolute path.")
        }
        guard FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path) else {
            throw AgentToolError.message("Parent directory does not exist: \(url.deletingLastPathComponent().path)")
        }
        if !overwrite, FileManager.default.fileExists(atPath: url.path) {
            throw AgentToolError.message("File already exists at \(url.path). Pass overwrite: true to replace it.")
        }
        if let requiredExtension, url.pathExtension.lowercased() != requiredExtension {
            throw AgentToolError.message("output_path must end with .\(requiredExtension).")
        }
        return url
    }
}
