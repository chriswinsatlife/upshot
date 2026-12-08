import AppKit
import Foundation
import ScreenCaptureKit
import UniformTypeIdentifiers

nonisolated enum AutomationError: LocalizedError {
    case message(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .message(let message): message
        case .cancelled: "The capture was cancelled."
        }
    }
}

enum AutomationActions {
    private static var runningCapture: (requestID: UUID, action: CaptureHotkeyAction, task: Task<JSONValue, Error>)?
    private static var latestCaptureRequestID: UUID?

    static var isCapturing: Bool { runningCapture != nil }

    static func perform(_ action: CaptureHotkeyAction, parameters: [String: String] = [:]) async throws -> JSONValue {
        let operationID = UUID().uuidString
        let started = ContinuousClock.now
        AppLog.event("automation", "automation_action_started", fields: ["action": action.route, "operation_id": operationID])
        do {
            let result = try await execute(action, parameters: parameters)
            AppLog.event("automation", "automation_action_completed", fields: ["action": action.route, "operation_id": operationID, "outcome": "success", "duration": String(describing: started.duration(to: .now))])
            return result
        } catch {
            AppLog.event("automation", "automation_action_completed", fields: ["action": action.route, "operation_id": operationID, "outcome": isCancellation(error) ? "cancelled" : "failed", "error": AppLog.error(error), "duration": String(describing: started.duration(to: .now))])
            throw error
        }
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if case AutomationError.cancelled? = error as? AutomationError { return true }
        return false
    }

    private static func execute(_ action: CaptureHotkeyAction, parameters: [String: String]) async throws -> JSONValue {
        if action.route.hasPrefix("capture/") {
            return try await replaceRunningCapture(with: action, parameters: parameters)
        }
        if AutomationAnnotationActions.actions.contains(action) {
            try await AutomationAnnotationActions.perform(action, parameters: parameters)
            return ["action": .string(action.route), "status": "accepted"]
        }
        let manager = ScreenRecordingManager.shared
        switch action {
        case .toggleCrosshair: AreaSelectionActions.toggleCrosshair()
        case .toggleMagnifier: AreaSelectionActions.toggleMagnifier()
        case .toggleDesktopIcons: try DesktopIconVisibilityService.toggleDesktopIcons()
        case .captureHistory: CaptureHistoryActions.openCaptureHistory()
        case .recordingTogglePen:
            try requireRecordingState([.recording])
            RecordingPenPresenter.toggleLivePen()
        case .recordingClearPen:
            try requireRecordingState([.recording])
            RecordingPenPresenter.clearLivePen()
        case .libraryCopyText, .libraryDetectCodes:
            let library = CaptureLibraryModel.shared
            guard !library.isBusy, library.selectedItems.count == 1, let item = library.selectedItems.first, !item.isVideo else {
                throw AutomationError.message("Select one screenshot in an idle Library before using this action.")
            }
            if action == .libraryCopyText { await CaptureTextActions.copyText(at: item.fileURL) }
            else { await CaptureCodeActions.detectCodes(at: item.fileURL) }
        case .screenRecording:
            RecordingPickerPresenter.shared.show()
        case .recordingStart where !manager.isActive, .recordingToggle where !manager.isActive:
            guard !manager.isActive else { throw AutomationError.message("A recording is already active.") }
            let countdown: Int
            if let rawCountdown = parameters["countdown"] {
                guard let parsed = Int(rawCountdown), (0...3600).contains(parsed) else {
                    throw AutomationError.message("Countdown must be an integer between 0 and 3600 seconds.")
                }
                countdown = parsed
            } else {
                countdown = UpshotPreferences.recordingStartDelaySeconds
            }
            let source = try await AutomationTargetResolver.recordingSource(
                displaySelector: parameters["display"],
                windowSelector: parameters["window"],
                appSelector: parameters["app"],
                rectString: parameters["rect"]
            )
            guard !manager.isActive else { throw AutomationError.message("A recording is already active.") }
            manager.startRecording(source: source, countdownSeconds: countdown)
            guard await manager.waitForRecordingStart() else { throw CancellationError() }
            if let activeURL = manager.activeSessionDirectoryURL {
                return ["action": .string(action.route), "status": "recording", "sessionPath": .string(activeURL.path)]
            }
        case .recordingStart:
            throw AutomationError.message("A recording is already active.")
        case .recordingStop, .recordingToggle:
            try requireRecordingState([.recording, .paused])
            if parameters["wait"] == "true" {
                let session = try await manager.stopRecordingAndWait()
                var payload: [String: JSONValue] = [
                    "action": .string(action.route),
                    "status": "finished",
                    "recording": .string(AgentProjects.id(for: session)),
                    "name": .string(session.displayName),
                    "path": .string(session.directoryURL.path),
                ]
                if let manifest = session.loadCaptureManifest() {
                    payload["durationSeconds"] = .number((manifest.duration * 100).rounded() / 100)
                }
                return .object(payload)
            }
            manager.stopRecording()
        case .recordingPause:
            try requireRecordingState([.recording])
            manager.pauseRecording()
        case .recordingResume:
            try requireRecordingState([.paused])
            manager.resumeRecording()
        case .recordingRestart:
            try requireRecordingState([.recording, .paused])
            manager.restartRecording()
        case .recordingDiscard:
            try requireRecordingState([.recording, .paused])
            manager.deleteRecording()
        case .editorOpen:
            let url = try editorURL(parameters["path"], video: false)
            guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true else {
                throw AutomationError.message("The screenshot editor requires an image file.")
            }
            guard let open = CaptureShelfPresenter.shared.onAnnotate else { throw AutomationError.message("The screenshot editor is not ready.") }
            let historyURL = ScreenshotHistoryStore.shared.importScreenshot(from: url)
            open(historyURL)
        case .recordingEditorOpen:
            let url = try editorURL(parameters["path"], video: true)
            guard RecordingSession.isSessionDirectory(url) || UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true else {
                throw AutomationError.message("The recording editor requires a recording project or video file.")
            }
            guard let open = RecordingProjectOpener.shared.openHandler else { throw AutomationError.message("The recording editor is not ready.") }
            open(url)
        case .library: CaptureLibraryModel.shared.show(filter: .all)
        case .libraryScreenshots: CaptureLibraryModel.shared.show(filter: .screenshots)
        case .libraryRecordings: CaptureLibraryModel.shared.show(filter: .recordings)
        case .libraryRefresh: CaptureLibraryModel.shared.refresh()
        case .libraryPreview, .libraryEdit, .libraryRename, .libraryCopy, .libraryExport, .libraryReveal, .libraryTrash:
            let library = CaptureLibraryModel.shared
            guard !library.isBusy, !library.selectedItems.isEmpty else {
                throw AutomationError.message("Select captures in an idle Library before using this action.")
            }
            let operation: CaptureLibraryAction
            switch action {
            case .libraryPreview: operation = .preview
            case .libraryEdit: operation = .edit
            case .libraryRename: operation = .rename
            case .libraryCopy: operation = .copy
            case .libraryExport: operation = .export
            case .libraryReveal: operation = .reveal
            default: operation = .trash
            }
            if [.libraryPreview, .libraryEdit, .libraryRename].contains(action), library.selectedItems.count != 1 {
                throw AutomationError.message("This Library action requires exactly one selected capture.")
            }
            library.perform(operation)
        case .editorSave, .editorSaveCopy, .editorDone, .editorShare, .editorUndo, .editorRedo:
            try AutomationEditorActions.perform(action)
        case .recordingEditorSave, .recordingEditorUndo, .recordingEditorRedo, .recordingEditorPlay, .recordingEditorPause,
             .recordingEditorExport, .recordingEditorExportAudio, .recordingEditorCancelExport, .recordingEditorExportGIF:
            let url = try editorURL(parameters["path"], video: true)
            guard let model = StudioProjectRegistry.shared.editorModel(for: url), model.isLoaded else {
                throw AutomationError.message("Open the recording project in its editor before using this action.")
            }
            if action != .recordingEditorCancelExport, model.exportState.isExporting || model.shareState.isBusy {
                throw AutomationError.message("The recording editor is exporting or sharing.")
            }
            switch action {
            case .recordingEditorSave:
                guard model.saveProject() else { throw AutomationError.message("The recording project could not be saved.") }
            case .recordingEditorUndo: model.undo()
            case .recordingEditorRedo: model.redo()
            case .recordingEditorPlay: model.play()
            case .recordingEditorPause: model.pause()
            case .recordingEditorExport: model.export()
            case .recordingEditorExportGIF:
                model.exportDeliveryOptions.format = .gif
                model.export()
            case .recordingEditorExportAudio:
                guard model.hasAudio else { throw AutomationError.message("The recording has no audio to export.") }
                model.exportAudio()
            default: model.cancelExport()
            }
        case .restoreLastCapture: CaptureHistoryActions.restoreLastCapture()
        case .settings, .settingsScreenshots, .settingsVideo, .settingsOverlay, .settingsMCP, .settingsCloud, .settingsAbout:
            guard let tab = SettingsTab(rawValue: String(action.route.split(separator: "/").last!)) else {
                throw AutomationError.message("Unknown settings tab.")
            }
            SettingsWindowController.show(tab: tab)
        case .screenshotsFolder:
            let directory = UpshotPreferences.exportDirectory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            guard NSWorkspace.shared.open(directory) else { throw AutomationError.message("The screenshots folder could not be opened.") }
        default: throw AutomationError.message("Unsupported action: \(action.route)")
        }
        return ["action": .string(action.route), "status": "accepted"]
    }

    private static func replaceRunningCapture(with action: CaptureHotkeyAction, parameters: [String: String]) async throws -> JSONValue {
        let requestID = UUID()
        latestCaptureRequestID = requestID
        if let running = runningCapture {
            AppLog.event("automation", "running_capture_replaced", fields: ["previous_action": running.action.route, "action": action.route])
            running.task.cancel()
            _ = await running.task.result
        }
        guard latestCaptureRequestID == requestID else { throw AutomationError.cancelled }
        let task = Task { @MainActor in try await capture(action, parameters: parameters) }
        runningCapture = (requestID, action, task)
        defer { if runningCapture?.requestID == requestID { runningCapture = nil } }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private static func requireRecordingState(_ states: [ScreenRecordingState]) throws {
        guard states.contains(ScreenRecordingManager.shared.state) else {
            throw AutomationError.message("The current recording state does not allow this action.")
        }
    }

    private static func editorURL(_ path: String?, video: Bool) throws -> URL {
        if let path {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard FileManager.default.fileExists(atPath: url.path) else { throw AutomationError.message("The editor file does not exist.") }
            return url
        }
        ScreenshotHistoryStore.shared.reload()
        guard let item = ScreenshotHistoryStore.shared.recentItems.first(where: { $0.isVideo == video }) else {
            throw AutomationError.message(video ? "No recording exists in history." : "No screenshot exists in history.")
        }
        return item.editorURL
    }

    private static func capture(_ action: CaptureHotkeyAction, parameters: [String: String]) async throws -> JSONValue {
        let overwrite = parameters["overwrite"] == "true"
        let copyToClipboard = parameters["clipboard"] == "true"
        let parsedDelay: Int?
        if let rawDelay = parameters["delay"] {
            guard let delay = Int(rawDelay), (0...3600).contains(delay) else {
                throw AutomationError.message("Delay must be an integer between 0 and 3600 seconds.")
            }
            parsedDelay = delay
        } else {
            parsedDelay = nil
        }

        if action == .textCapture {
            let text: String
            let hasHeadlessTarget = parameters["display"] != nil || parameters["window"] != nil
                || parameters["app"] != nil || parameters["rect"] != nil
            if hasHeadlessTarget {
                let captured = try await captureHeadlessTarget(parameters: parameters, delay: parsedDelay ?? 0)
                text = try await ImageTextRecognizer.recognizeCaptureText(at: captured)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw AutomationError.message("No text was recognized.")
                }
                if copyToClipboard {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            } else {
                switch await CaptureCoordinator.shared.captureTextAwaiting() {
                case .copied(let recognized): text = recognized
                case .cancelled: throw AutomationError.cancelled
                case .noTextFound: throw AutomationError.message("No text was recognized.")
                case .captureFailed: throw AutomationError.message("Text capture failed.")
                case .recognitionFailed: throw AutomationError.message("Text recognition failed.")
                }
            }
            if let output = parameters["output"] {
                let destination = URL(fileURLWithPath: output)
                try Data(text.utf8).write(to: destination, options: overwrite ? .atomic : .withoutOverwriting)
                return ["path": .string(destination.path), "text": .string(text)]
            }
            return ["text": .string(text)]
        }
        let captured: URL?
        switch action {
        case .fullscreen:
            if let displaySelector = parameters["display"] {
                let content = try await AutomationTargetResolver.availableContent()
                let display = try AutomationTargetResolver.resolveDisplay(displaySelector, from: content.displays)
                captured = await CaptureCoordinator.shared.captureFullscreenAwaiting(
                    displayID: display.displayID,
                    delaySeconds: parsedDelay
                )
            } else {
                captured = await CaptureCoordinator.shared.captureFullscreenAwaiting(delaySeconds: parsedDelay)
            }
        case .window:
            if parameters["window"] != nil || parameters["app"] != nil {
                let content = try await AutomationTargetResolver.availableContent()
                let window = try AutomationTargetResolver.resolveWindow(
                    windowSelector: parameters["window"],
                    appSelector: parameters["app"],
                    from: content.windows
                )
                captured = try await CaptureCoordinator.shared.captureWindowAwaiting(
                    window,
                    includeShadow: UpshotPreferences.captureWindowShadow,
                    delaySeconds: parsedDelay ?? 0
                )
            } else {
                captured = await CaptureCoordinator.shared.captureWindowAwaiting()
            }
        case .area:
            if let rectString = parameters["rect"] {
                let quartzRect = try AutomationTargetResolver.parseQuartzRect(rectString)
                let explicitDisplay: SCDisplay?
                if let displaySelector = parameters["display"] {
                    let content = try await AutomationTargetResolver.availableContent()
                    explicitDisplay = try AutomationTargetResolver.resolveDisplay(displaySelector, from: content.displays)
                } else {
                    explicitDisplay = nil
                }
                let appKitRect = AutomationTargetResolver.appKitRect(quartzRect: quartzRect, display: explicitDisplay)
                captured = try await CaptureCoordinator.shared.captureRectAwaiting(
                    appKitRect: appKitRect,
                    delaySeconds: parsedDelay ?? 0
                )
            } else {
                captured = await CaptureCoordinator.shared.captureAreaAwaiting()
            }
        case .allInOne:
            captured = await CaptureCoordinator.shared.captureAllInOneAwaiting()
            if captured == nil, CaptureCoordinator.shared.lastAllInOneDispatchedWithoutScreenshot {
                guard parameters["output"] == nil else { throw AutomationError.message("All-In-One produced no screenshot for the output destination.") }
                return ["action": .string(action.route), "status": "accepted"]
            }
        case .smartElement: captured = await CaptureCoordinator.shared.captureSmartElementAwaiting()
        case .scrollingCapture: captured = await CaptureCoordinator.shared.captureScrollingAwaiting()
        case .previousArea:
            captured = await CaptureCoordinator.shared.capturePreviousAreaAwaiting()
        case .areaCopy, .areaSave, .areaUpload, .selfTimer:
            if action == .areaUpload, !CloudUploader.shared.isConfigured { throw CloudUploadError.notConfigured }
            let seconds: Int
            if action == .selfTimer {
                guard let delay = Int(parameters["delay"] ?? "5"), (1...3600).contains(delay) else {
                    throw AutomationError.message("Self-timer delay must be between 1 and 3600 seconds.")
                }
                seconds = delay
            } else { seconds = UpshotPreferences.captureDelaySeconds }
            captured = await CaptureCoordinator.shared.captureAreaAwaiting(delaySeconds: seconds, presentsPreview: false)
        default: throw AutomationError.message("Unsupported capture action.")
        }
        guard let captured else { throw AutomationError.cancelled }
        var result: [String: JSONValue] = ["path": .string(captured.path)]
        switch action {
        case .areaCopy: try ScreenshotFileActions.copyImageToClipboard(from: captured)
        case .areaSave: result["path"] = .string(try ScreenshotFileActions.saveToDefaultLocation(from: captured).path)
        case .areaUpload:
            let upload = try await CloudUploader.shared.upload(itemID: UUID(), fileURL: captured)
            ScreenshotHistoryStore.shared.setCloudURL(for: captured, cloudURL: upload.url)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(upload.url, forType: .string)
            result["url"] = .string(upload.url)
        default:
            if copyToClipboard {
                try ScreenshotFileActions.copyImageToClipboard(from: captured)
            }
        }
        if let output = parameters["output"] {
            let destination = URL(fileURLWithPath: output)
            guard destination.pathExtension.lowercased() == "png" else { throw AutomationError.message("Screenshot output requires a .png extension.") }
            if overwrite, FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: captured, to: destination)
            if let payload = ScreenshotFileActions.fileMetadataPayload(forHistoryFile: captured) {
                await Task.detached(priority: .userInitiated) {
                    ScreenshotMetadataWriter.write(payload, to: destination)
                }.value
            }
            result["path"] = .string(destination.path)
        }
        if action == .selfTimer {
            CaptureShelf.shared.add(url: captured)
        }
        if [.areaCopy, .areaSave, .areaUpload].contains(action),
           AfterCaptureActions.isEnabled(.showOverlay, for: .screenshot) {
            CaptureShelf.shared.show(existing: captured, kind: .image)
        }
        if [.areaCopy, .areaSave, .areaUpload, .selfTimer].contains(action),
           AfterCaptureActions.isEnabled(.showOverlay, for: .screenshot) {
            CaptureShelfPresenter.shared.show(displayID: ActiveDisplayResolver.activeDisplayID(preferPointer: true))
        }
        AppLog.event("automation", "automation_capture_completed", fields: ["action": String(describing: action.route)])
        return .object(result)
    }

    private static func captureHeadlessTarget(parameters: [String: String], delay: Int) async throws -> URL {
        let content = try await AutomationTargetResolver.availableContent()
        let captured: URL?
        if parameters["window"] != nil || parameters["app"] != nil {
            let window = try AutomationTargetResolver.resolveWindow(
                windowSelector: parameters["window"],
                appSelector: parameters["app"],
                from: content.windows
            )
            captured = try await CaptureCoordinator.shared.captureWindowAwaiting(
                window,
                includeShadow: false,
                delaySeconds: delay,
                presentsPreview: false
            )
        } else if let rectString = parameters["rect"] {
            let quartzRect = try AutomationTargetResolver.parseQuartzRect(rectString)
            let explicitDisplay = try parameters["display"].map { try AutomationTargetResolver.resolveDisplay($0, from: content.displays) }
            let appKitRect = AutomationTargetResolver.appKitRect(quartzRect: quartzRect, display: explicitDisplay)
            captured = try await CaptureCoordinator.shared.captureRectAwaiting(
                appKitRect: appKitRect,
                delaySeconds: delay,
                presentsPreview: false
            )
        } else {
            let display = try AutomationTargetResolver.resolveDisplay(parameters["display"], from: content.displays)
            captured = await CaptureCoordinator.shared.captureFullscreenAwaiting(
                displayID: display.displayID,
                delaySeconds: delay,
                presentsPreview: false
            )
        }
        guard let captured else { throw AutomationError.cancelled }
        return captured
    }
}
