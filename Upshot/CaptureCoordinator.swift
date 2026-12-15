
import AppKit
import AVFAudio
import ImageIO
import ScreenCaptureKit
import SwiftUI

enum CaptureTextOutcome {
    case cancelled
    case noTextFound
    case captureFailed
    case recognitionFailed
    case copied(String)
}

@Observable
final class CaptureCoordinator {

    static let shared = CaptureCoordinator()

    var onShowPreview: ((URL, CGDirectDisplayID?, CaptureSource?) -> URL)?

    private(set) var lastAllInOneDispatchedWithoutScreenshot = false

    private init() {}

    private var textCaptureInProgress = false


    func captureAllInOne() {
        Task { await captureAllInOneAwaiting() }
    }

    @discardableResult
    func captureAllInOneAwaiting() async -> URL? {
        lastAllInOneDispatchedWithoutScreenshot = false
        do {
            guard let selection = try await AreaCaptureSelection.shared.select(allInOne: true, delaySeconds: UpshotPreferences.captureDelaySeconds,
                                                                              includeWindowShadow: UpshotPreferences.captureWindowShadow) else { return nil }
            if selection.recognizesText {
                lastAllInOneDispatchedWithoutScreenshot = true
                AppLog.event("capture", "all_in_one_capture_text_requested", fields: ["delay_seconds": String(describing: selection.delaySeconds)])
                guard let image = try await ScreenshotManager.shared.image(for: selection, delaySeconds: selection.delaySeconds) else { return nil }
                await recognizeAndCopyText(in: image)
                return nil
            }
            switch selection.kind {
            case .recording(let output):
                lastAllInOneDispatchedWithoutScreenshot = true
                await recordAllInOneArea(selection.rect, output: output)
                return nil
            case .scrolling:
                return await captureScrollingAwaiting(selection: selection)
            case .area, .element, .window, .fullscreen:
                guard let url = try await ScreenshotManager.shared.capture(selection, includeShadow: UpshotPreferences.captureWindowShadow,
                                                                           delaySeconds: selection.delaySeconds) else { return nil }
                return await processAndFinishCapture(url: url, displayID: ScreenshotManager.shared.lastAreaCaptureDisplayID, source: ScreenshotManager.shared.lastAreaCaptureSource)
            }
        } catch is CancellationError {
            return nil
        } catch {
            AppLog.event("capture", "all_in_one_capture_failed", fields: ["error": AppLog.error(error)])
            CaptureTextFeedbackPresenter.shared.showFailure(title: "Capture failed", displayID: ActiveDisplayResolver.activeDisplayID(preferPointer: true))
            return nil
        }
    }

    @discardableResult
    func captureScrollingAwaiting(selection: AreaCaptureSelectionResult? = nil) async -> URL? {
        guard let result = await ScrollingCaptureSession.shared.capture(selection: selection) else { return nil }
        return await processAndFinishCapture(url: result.url, displayID: result.displayID, source: result.source, skipBackgroundPreset: false)
    }

    func captureSmartElement() {
        Task { await captureSmartElementAwaiting() }
    }

    @discardableResult
    func captureSmartElementAwaiting() async -> URL? {
        guard let url = await ScreenshotManager.shared.captureArea(includeShadow: UpshotPreferences.captureWindowShadow,
                                                                  delaySeconds: UpshotPreferences.captureDelaySeconds,
                                                                  smartElement: true) else { return nil }
        return await processAndFinishCapture(url: url, displayID: ScreenshotManager.shared.lastAreaCaptureDisplayID, source: ScreenshotManager.shared.lastAreaCaptureSource)
    }

    func capturePreviousArea() {
        Task { await capturePreviousAreaAwaiting() }
    }

    @discardableResult
    func capturePreviousAreaAwaiting() async -> URL? {
        guard let url = await ScreenshotManager.shared.capturePreviousArea(delaySeconds: UpshotPreferences.captureDelaySeconds) else { return nil }
        return await processAndFinishCapture(url: url, displayID: ScreenshotManager.shared.lastAreaCaptureDisplayID, source: ScreenshotManager.shared.lastAreaCaptureSource)
    }

    func captureText() {
        Task { await performCaptureText() }
    }


    @discardableResult
    func captureFullscreenAwaiting(displayID: CGDirectDisplayID? = nil, delaySeconds: Int? = nil, presentsPreview: Bool = true) async -> URL? {
        let targetDisplayID = displayID ?? ActiveDisplayResolver.activeDisplayID(preferPointer: false)
        if presentsPreview {
            CaptureShelfPresenter.shared.setTargetDisplay(targetDisplayID)
        }
        let countdown = delaySeconds ?? UpshotPreferences.captureDelaySeconds
        guard await CaptureCountdownPresenter.shared.runIfNeeded(
            seconds: countdown,
            displayID: targetDisplayID
        ) else { return nil }
        let probe = CaptureSourceProbe(tracksPointer: false)
        let source = probe.finish(.display(targetDisplayID))
        guard let url = await ScreenshotManager.shared.captureFullscreen(displayID: targetDisplayID) else { return nil }
        return await processAndFinishCapture(url: url, displayID: targetDisplayID, source: source, presentsPreview: presentsPreview)
    }

    @discardableResult
    func captureWindowAwaiting(_ window: SCWindow, includeShadow: Bool = UpshotPreferences.captureWindowShadow, delaySeconds: Int = 0, presentsPreview: Bool = true) async throws -> URL? {
        if delaySeconds > 0 {
            let appKitFrame = ActiveDisplayResolver.appKitRect(fromQuartz: window.frame)
            let displayID = NSScreen.screens.first(where: { $0.frame.intersects(appKitFrame) }).flatMap { ActiveDisplayResolver.displayID(for: $0) }
            guard await CaptureCountdownPresenter.shared.runIfNeeded(seconds: delaySeconds, displayID: displayID) else { return nil }
        }
        let url = try await ScreenshotManager.shared.captureWindow(window, includeShadow: includeShadow)
        return await processAndFinishCapture(
            url: url,
            displayID: ScreenshotManager.shared.lastAreaCaptureDisplayID,
            source: ScreenshotManager.shared.lastAreaCaptureSource,
            presentsPreview: presentsPreview
        )
    }

    @discardableResult
    func captureRectAwaiting(appKitRect: CGRect, delaySeconds: Int = 0, presentsPreview: Bool = true) async throws -> URL? {
        if delaySeconds > 0 {
            let displayID = NSScreen.screens.first(where: { $0.frame.intersects(appKitRect) }).flatMap { ActiveDisplayResolver.displayID(for: $0) }
            guard await CaptureCountdownPresenter.shared.runIfNeeded(seconds: delaySeconds, displayID: displayID) else { return nil }
        }
        let url = try await ScreenshotManager.shared.captureRect(appKitRect: appKitRect)
        return await processAndFinishCapture(
            url: url,
            displayID: ScreenshotManager.shared.lastAreaCaptureDisplayID,
            source: ScreenshotManager.shared.lastAreaCaptureSource,
            presentsPreview: presentsPreview
        )
    }

    @discardableResult
    func captureWindowAwaiting() async -> URL? {
        await performCaptureWindow()
    }

    @discardableResult
    func captureAreaAwaiting() async -> URL? {
        await performCaptureArea()
    }

    func captureAreaAwaiting(delaySeconds: Int, presentsPreview: Bool) async -> URL? {
        guard let url = await ScreenshotManager.shared.captureArea(
            includeShadow: UpshotPreferences.captureWindowShadow,
            delaySeconds: delaySeconds
        ) else { return nil }
        return await processAndFinishCapture(url: url, displayID: ScreenshotManager.shared.lastAreaCaptureDisplayID,
                                             source: ScreenshotManager.shared.lastAreaCaptureSource, presentsPreview: presentsPreview)
    }

    @discardableResult
    func captureTextAwaiting() async -> CaptureTextOutcome {
        await performCaptureText()
    }

    @discardableResult
    private func performCaptureWindow() async -> URL? {
        let captured = await ScreenshotManager.shared.captureWindow(
            includeShadow: UpshotPreferences.captureWindowShadow,
            delaySeconds: UpshotPreferences.captureDelaySeconds
        )
        let source = ScreenshotManager.shared.lastAreaCaptureSource
        guard let url = captured else { return nil }
        let displayID = ScreenshotManager.shared.lastAreaCaptureDisplayID
        return await processAndFinishCapture(url: url, displayID: displayID, source: source)
    }

    @discardableResult
    private func performCaptureArea() async -> URL? {
        let captured = await ScreenshotManager.shared.captureArea(
            includeShadow: UpshotPreferences.captureWindowShadow,
            delaySeconds: UpshotPreferences.captureDelaySeconds
        )
        let source = ScreenshotManager.shared.lastAreaCaptureSource
        guard let url = captured else { return nil }
        let displayID = ScreenshotManager.shared.lastAreaCaptureDisplayID
        return await processAndFinishCapture(url: url, displayID: displayID, source: source)
    }

    @discardableResult
    private func performCaptureText() async -> CaptureTextOutcome {
        guard !textCaptureInProgress else { return .cancelled }
        textCaptureInProgress = true
        defer { textCaptureInProgress = false }
        let image: CGImage
        do {
            guard let selected = try await TextCaptureSelection().select() else { return .cancelled }
            image = selected
        } catch is CancellationError {
            return .cancelled
        } catch {
            AppLog.event("capture", "capture_text_capture_failed", fields: ["error": AppLog.error(error)])
            CaptureTextFeedbackPresenter.shared.showFailure(title: "Capture failed", displayID: ActiveDisplayResolver.activeDisplayID(preferPointer: true))
            return .captureFailed
        }
        return await recognizeAndCopyText(in: image)
    }

    @discardableResult
    private func recognizeAndCopyText(in image: CGImage) async -> CaptureTextOutcome {
        let displayID = ActiveDisplayResolver.activeDisplayID(preferPointer: true)
        let text: String
        do {
            text = try await ImageTextRecognizer.recognizeText(in: image)
        } catch is CancellationError {
            AppLog.event("capture", "capture_text_recognition_cancelled")
            return .cancelled
        } catch {
            AppLog.event("capture", "capture_text_recognition_failed", fields: ["error": AppLog.error(error)])
            CaptureTextFeedbackPresenter.shared.showFailure(title: "Text recognition failed", displayID: displayID)
            return .recognitionFailed
        }

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            CaptureTextFeedbackPresenter.shared.showNoTextFound(displayID: displayID)
            if UpshotPreferences.playSounds {
                NSSound.beep()
            }
            return .noTextFound
        }

        let pasteboard = NSPasteboard.general
        let previousText = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        let written = pasteboard.setString(text, forType: .string)
        AppLog.event("capture", "capture_text_clipboard_written", fields: ["characters": String(text.count), "written": String(describing: written)])
        if written {
            keepCapturedTextAfterClipboardRestore(text, previousText: previousText, changeCount: pasteboard.changeCount)
        }
        CaptureTextFeedbackPresenter.shared.showCopied(text: text, displayID: displayID)
        if UpshotPreferences.playSounds {
            CaptureTextSound.play()
        }
        return .copied(text)
    }

    private static let transientPasteboardType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let concealedPasteboardType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let clipboardRestoreWatchDuration: TimeInterval = 1.5

    private func keepCapturedTextAfterClipboardRestore(_ text: String, previousText: String?, changeCount: Int) {
        Task {
            let pasteboard = NSPasteboard.general
            let start = Date()
            func elapsedMilliseconds() -> String { String(format: "%.0f", Date().timeIntervalSince(start) * 1000) }
            while Date().timeIntervalSince(start) < Self.clipboardRestoreWatchDuration {
                try? await Task.sleep(for: .milliseconds(50))
                guard pasteboard.changeCount != changeCount else { continue }
                let types = pasteboard.types ?? []
                let restoredPreviousContents = types.contains(Self.transientPasteboardType)
                    && !types.contains(Self.concealedPasteboardType)
                    && pasteboard.string(forType: .string) == previousText
                guard restoredPreviousContents else {
                    AppLog.event("capture", "capture_text_clipboard_checked", fields: ["outcome": "replaced", "milliseconds": elapsedMilliseconds()])
                    return
                }
                pasteboard.clearContents()
                let rewritten = pasteboard.setString(text, forType: .string)
                AppLog.event("capture", "capture_text_clipboard_checked", fields: [
                    "outcome": "previous_contents_restored_by_another_app",
                    "milliseconds": elapsedMilliseconds(),
                    "rewritten": String(describing: rewritten)
                ])
                return
            }
            AppLog.event("capture", "capture_text_clipboard_checked", fields: ["outcome": "retained", "milliseconds": elapsedMilliseconds()])
        }
    }

    func recordFullscreen(_ display: SCDisplay) {
        ScreenRecordingManager.shared.startRecording(
            source: ScreenRecordingSource(kind: .fullscreen(display)),
            countdownSeconds: UpshotPreferences.recordingStartDelaySeconds
        )
    }

    func recordWindow(_ window: SCWindow) {
        ScreenRecordingManager.shared.startRecording(
            source: ScreenRecordingSource(kind: .window(window)),
            countdownSeconds: UpshotPreferences.recordingStartDelaySeconds
        )
    }

    private func recordAllInOneArea(_ rect: CGRect, output: RecordingOutputMode) async {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.screens.first { $0.frame.intersects(rect) }
        await RecordingSourceCatalog.shared.refresh()
        guard let screen, let displayID = ActiveDisplayResolver.displayID(for: screen),
              let display = RecordingSourceCatalog.shared.displays.first(where: { $0.displayID == displayID }) else {
            AppLog.event("recording", "all_in_one_recording_start_failed", fields: ["mode": output.rawValue, "reason": "display_unavailable"])
            CaptureTextFeedbackPresenter.shared.showFailure(title: "Recording failed", displayID: ActiveDisplayResolver.activeDisplayID(preferPointer: true))
            return
        }
        let area = RecordingAreaGeometry.snapped(rect.intersection(screen.frame), scale: screen.backingScaleFactor, ratio: nil, in: screen.frame)
        UpshotPreferences.recordingAreaLastSelection = (displayID, area)
        RecordingOutputModeCoordinator.shared.setPendingMode(output)
        AppLog.event("recording", "all_in_one_recording_requested", fields: ["mode": output.rawValue, "display": String(displayID), "x": String(describing: area.minX), "y": String(describing: area.minY), "width": String(describing: area.width), "height": String(describing: area.height)])
        recordArea(display, rect: area)
        if !ScreenRecordingManager.shared.isActive {
            RecordingOutputModeCoordinator.shared.clearPendingMode()
            AppLog.event("recording", "recording_output_mode_rejected", fields: ["mode": output.rawValue, "reason": "recording_not_started"])
        }
    }

    func recordArea(_ display: SCDisplay, rect: CGRect) {
        ScreenRecordingManager.shared.startRecording(
            source: ScreenRecordingSource(kind: .area(display: display, rect: rect)),
            countdownSeconds: UpshotPreferences.recordingStartDelaySeconds
        )
    }


    @discardableResult
    @MainActor
    private func processAndFinishCapture(url: URL, displayID: CGDirectDisplayID?, source: CaptureSource?, presentsPreview: Bool = true, skipBackgroundPreset: Bool? = nil) async -> URL? {
        let operationID = UUID().uuidString
        let started = ContinuousClock.now
        let metadata = ScreenshotManager.shared.lastCaptureMetadata
        do {
            let processedURL = try await ScreenshotOutputService.processCapture(
                at: url, captureType: metadata.captureType, appName: source?.appName ?? "Upshot",
                displayID: displayID, captureBounds: metadata.bounds, sourceScale: metadata.sourceScale,
                cursor: metadata.cursor, skipBackgroundPreset: skipBackgroundPreset ?? metadata.skipBackgroundPreset, capturedAt: metadata.capturedAt
            )
            let result = finishCapture(url: processedURL, displayID: displayID, source: source, presentsPreview: presentsPreview)
            AppLog.event("capture", "capture_completed", fields: ["operation_id": operationID, "type": metadata.captureType.rawValue, "outcome": "success", "duration": String(describing: started.duration(to: .now))])
            return result
        } catch is CancellationError {
            AppLog.event("capture", "capture_completed", fields: ["operation_id": operationID, "type": metadata.captureType.rawValue, "outcome": "cancelled", "duration": String(describing: started.duration(to: .now))])
            return nil
        } catch {
            AppLog.event("capture", "capture_completed", fields: ["operation_id": operationID, "type": metadata.captureType.rawValue, "outcome": "failed", "error": AppLog.error(error), "duration": String(describing: started.duration(to: .now))])
            CaptureTextFeedbackPresenter.shared.showFailure(title: "Capture failed", displayID: displayID)
            return nil
        }
    }

    @discardableResult
    private func finishCapture(url: URL, displayID: CGDirectDisplayID?, source: CaptureSource?, presentsPreview: Bool) -> URL {
        if UpshotPreferences.playSounds {
            CaptureFeedbackSound.shared.play()
        }
        let historyURL = presentsPreview
            ? showPreview(url: url, displayID: displayID, source: source)
            : ScreenshotHistoryStore.shared.importScreenshot(from: url, source: source)
        if UpshotPreferences.recognitionDetectCodes {
            Task { await CaptureCodeActions.detectCodes(at: historyURL, displayID: displayID) }
        }
        return historyURL
    }

    @discardableResult
    private func showPreview(url: URL, displayID: CGDirectDisplayID?, source: CaptureSource?) -> URL {
        guard let onShowPreview else {
            let historyURL = ScreenshotHistoryStore.shared.importScreenshot(from: url, source: source)
            CaptureShelf.shared.add(url: historyURL)
            if AfterCaptureActions.isEnabled(.showOverlay, for: .screenshot) {
                CaptureShelfPresenter.shared.show(displayID: displayID)
            }
            return historyURL
        }

        return onShowPreview(url, displayID, source)
    }
}

private nonisolated final class CaptureFeedbackSound: @unchecked Sendable {
    static let shared = CaptureFeedbackSound()

    private let soundURL = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif")
    private let queue = DispatchQueue(label: "co.chrisyork.upshot.capture-feedback-sound", qos: .userInitiated)
    private var player: AVAudioPlayer?

    func play() {
        let requested = ProcessInfo.processInfo.systemUptime
        queue.async { [self] in
            let started = ProcessInfo.processInfo.systemUptime
            let player: AVAudioPlayer
            do {
                player = try self.player ?? AVAudioPlayer(contentsOf: soundURL)
            } catch {
                AppLog.event("capture", "capture_sound_unavailable", fields: ["error": AppLog.error(error)])
                return
            }
            self.player = player
            player.currentTime = 0
            let playing = player.play()
            let finished = ProcessInfo.processInfo.systemUptime
            AppLog.event("capture", "capture_sound_played", fields: [
                "play_milliseconds": String(format: "%.1f", (finished - started) * 1000),
                "playing": String(describing: playing),
                "queue_wait_milliseconds": String(format: "%.1f", (started - requested) * 1000)
            ])
        }
    }
}
