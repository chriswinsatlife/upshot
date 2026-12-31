import AppKit
import AVFoundation
@preconcurrency import CoreMedia
import Observation
import ScreenCaptureKit

enum ScreenRecordingState: Equatable {
    case idle
    case starting
    case recording
    case paused
    case finishing
}

enum ScreenRecordingSourceMode: String, CaseIterable, Identifiable {
    case fullscreen
    case window
    case area

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullscreen:
            "Full Screen"
        case .window:
            "Window"
        case .area:
            "Area"
        }
    }

    var systemImage: String {
        switch self {
        case .fullscreen:
            "display"
        case .window:
            "macwindow"
        case .area:
            "rectangle.dashed"
        }
    }
}

struct ScreenRecordingSource {
    enum Kind {
        case device(String)
        case fullscreen(SCDisplay)
        case window(SCWindow)
        case area(display: SCDisplay, rect: CGRect)
    }

    let kind: Kind

    var deviceID: String? {
        if case .device(let id) = kind { return id }
        return nil
    }

    var captureSource: CaptureSource? {
        switch kind {
        case .device: return nil
        case .window(let window):
            guard let app = window.owningApplication else { return nil }
            let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = CaptureSource(
                bundleIdentifier: app.bundleIdentifier.isEmpty ? nil : app.bundleIdentifier,
                appName: app.applicationName,
                windowTitle: title?.isEmpty == false ? title : nil
            )
            return CaptureContextProbe.enrich(base, pid: app.processID)
        case .fullscreen(let display), .area(let display, _):
            return CaptureSourceProbe(tracksPointer: false).finish(.display(display.displayID))
        }
    }

    var displayID: CGDirectDisplayID? {
        switch kind {
        case .fullscreen(let display):
            display.displayID
        case .window, .device:
            nil
        case .area(let display, _):
            display.displayID
        }
    }
}

private enum ScreenRecordingFinishAction: String, Equatable {
    case preview
    case discard
    case restart
    case terminate
}

nonisolated struct ScreenRecordingCaptureOptions: Sendable {
    var capturesSystemAudio = false
    var microphoneDeviceID: String?
    var cameraDeviceID: String?

    @MainActor
    static func fromPreferences() -> ScreenRecordingCaptureOptions {
        var options = ScreenRecordingCaptureOptions()
        options.capturesSystemAudio = UpshotPreferences.recordingSystemAudio
        let micID = UpshotPreferences.recordingMicrophoneDeviceID
        options.microphoneDeviceID = micID.isEmpty ? nil : micID
        let cameraID = UpshotPreferences.recordingCameraDeviceID
        options.cameraDeviceID = cameraID.isEmpty ? nil : cameraID
        return options
    }
}

// The writers discard paused time independently. If one source first delivers
// video after Resume, only the active gap between first frames belongs in Studio.
nonisolated private struct RecordingInputTiming {
    private var pauseStart: TimeInterval?
    private var pauses: [Range<TimeInterval>] = []

    mutating func pause(at uptime: TimeInterval) {
        pauseStart = uptime
    }

    mutating func resume(at uptime: TimeInterval) {
        if let pauseStart, uptime > pauseStart { pauses.append(pauseStart..<uptime) }
        pauseStart = nil
    }

    func cameraLeadIn(camera: TimeInterval, screen: TimeInterval) -> TimeInterval {
        let gap = min(camera, screen)..<max(camera, screen)
        let active = pauses.reduce(gap.upperBound - gap.lowerBound) { duration, pause in
            let overlap = pause.clamped(to: gap)
            return duration - (overlap.upperBound - overlap.lowerBound)
        }
        return camera < screen ? -active : active
    }
}

@MainActor
@Observable
final class ScreenRecordingManager {
    static let shared = ScreenRecordingManager()

    var state: ScreenRecordingState = .idle
    var elapsedTime: TimeInterval = 0
    var errorMessage: String?
    var onFinishRecording: ((RecordingSession, CGDirectDisplayID?) -> Void)?
    var onBeginFinishingRecording: ((RecordingSession) -> Void)?
    var onFailFinishingRecording: ((RecordingSession, String) -> Void)?

    private let capture = ScreenRecordingCapture()
    private let writer = ScreenRecordingWriter()
    private let pointerActivityRecorder = PointerActivityRecorder()
    private let keystrokeRecorder = RecordingKeystrokeRecorder()
    private var displayID: CGDirectDisplayID?
    private var session: RecordingSession?
    var activeSessionDirectoryURL: URL? { isActive ? session?.directoryURL : nil }
    private var manifest = CaptureManifest()
    private var expectsCameraTrack = false
    private var inputTiming = RecordingInputTiming()
    private var startedAt: Date?
    private var pausedAt: Date?
    private var accumulatedPauseDuration: TimeInterval = 0
    private var timer: Timer?
    private var finishAction: ScreenRecordingFinishAction = .preview
    private var isStopping = false
    private var currentSource: ScreenRecordingSource?
    private var deviceScreen: RecordingDeviceScreen?
    var recordsDeviceScreen: Bool { currentSource?.deviceID != nil }
    private var activityToken: NSObjectProtocol?
    private var terminationCompletion: ((RecordingSession?) -> Void)?
    private var stopWaiters: [UUID: CheckedContinuation<RecordingSession, Error>] = [:]
    private var startupTask: Task<Void, Never>?
    private var windowTrackingTask: Task<Void, Never>?

    var isActive: Bool {
        state != .idle
    }

    var formattedElapsedTime: String {
        let totalSeconds = max(0, Int(elapsedTime.rounded(.down)))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var menuBarTimerText: String? {
        switch state {
        case .recording, .paused:
            formattedElapsedTime
        case .idle, .starting, .finishing:
            nil
        }
    }

    private init() {}

    func startRecording(source: ScreenRecordingSource, countdownSeconds: Int = 0) {
        guard state == .idle else { return }
        guard !CaptureCountdownPresenter.shared.isRunning else { return }
        guard source.deviceID != nil || Self.ensureScreenCapturePermission() else { return }

        let targetDisplayID = source.displayID ?? ActiveDisplayResolver.activeDisplayID(preferPointer: true) ?? CGMainDisplayID()
        state = .starting
        elapsedTime = 0
        errorMessage = nil
        displayID = targetDisplayID
        currentSource = source
        finishAction = .preview
        isStopping = false

        CaptureShelfPresenter.shared.setTargetDisplay(targetDisplayID)
        RecordingControlPresenter.shared.show(displayID: targetDisplayID)
        RecordingAreaHighlightPresenter.shared.show(source: source)
        if source.deviceID == nil {
            RecordingPenPresenter.shared.prepare(source: source)
            RecordingPenPresenter.shared.onChange = { [writer] in writer.refreshPenFrame() }
        }

        startupTask = Task { [self] in
            defer {
                if Task.isCancelled, state == .starting, !isStopping {
                    deleteRecording()
                }
            }
            do {
                var requestedOptions = ScreenRecordingCaptureOptions.fromPreferences()
                if source.deviceID != nil {
                    guard await RecordingInputAuthorization.ensureAccess(for: .camera) else {
                        deleteRecording()
                        return
                    }
                    requestedOptions.capturesSystemAudio = false
                }
                let (options, inputWarnings) = await Self.resolveCaptureOptions(requestedOptions)
                guard state == .starting, !isStopping else { return }

                if !inputWarnings.isEmpty {
                    Self.presentInputWarnings(inputWarnings)
                }

                TeleprompterController.shared.beginRecordingSession(
                    displayID: targetDisplayID,
                    microphoneActive: options.microphoneDeviceID != nil
                )

                let session = try RecordingSessionStore.createSession()
                self.session = session
                let focusWarning = await RecordingFocusController.shared.begin()
                guard isStarting(session: session) else { return }
                if focusWarning != nil { AppLog.event("recording", "recording_focus_not_enabled") }
                let target: ScreenRecordingCaptureTarget?
                let width: Int
                let height: Int
                if let id = source.deviceID {
                    let device = RecordingDeviceScreen(deviceID: id, microphoneID: options.microphoneDeviceID)
                    deviceScreen = device
                    let dimensions = try await device.prepare()
                    guard isStarting(session: session) else { return }
                    target = nil
                    width = Int(dimensions.width)
                    height = Int(dimensions.height)
                } else {
                    let content = try await ScreenRecordingCapture.availableContent()
                    guard isStarting(session: session) else { return }
                    let screen = try Self.captureTarget(for: source, content: content, options: options)
                    target = screen
                    width = screen.width
                    height = screen.height
                    displayID = screen.displayID ?? targetDisplayID
                }

                try writer.setupWriter(
                    outputURL: session.screenURL,
                    videoWidth: width,
                    videoHeight: height,
                    mapsPenToWindowContent: target?.tracksDynamicGeometry ?? false,
                    includesSystemAudio: options.capturesSystemAudio,
                    includesMicrophone: options.microphoneDeviceID != nil
                )
                let warmsCapture = countdownSeconds > 0
                if warmsCapture {
                    writer.pause()
                    TeleprompterController.shared.setPaused(true)
                }

                let tracksPointer = target != nil
                capture.onVideoFrame = { [writer, pointerActivityRecorder] sampleBuffer in
                    if tracksPointer { pointerActivityRecorder.recordFrameGeometry(sampleBuffer) }
                    return writer.writeVideoSample(sampleBuffer)
                }
                let teleprompterEngine = TeleprompterController.shared.activeEngine
                capture.onAudioSample = { [writer] sampleBuffer, kind in
                    if kind == .microphone {
                        teleprompterEngine?.ingest(sampleBuffer)
                    }
                    writer.writeAudioSample(sampleBuffer, kind: kind)
                }
                capture.onError = { [weak self] error in
                    Task { @MainActor in
                        guard let self, self.session == session else { return }
                        self.handleCaptureError(error)
                    }
                }
                writer.onFailure = { [weak self] error in
                    Task { @MainActor in
                        guard let self, self.session == session else { return }
                        self.handleWriterFailure(error)
                    }
                }

                if warmsCapture {
                    if let target {
                        try await capture.startCapture(filter: target.filter, configuration: target.configuration)
                        guard isStarting(session: session) else { return }
                        startWindowTracking(source: source, target: target, options: options, session: session)
                    }
                    AppLog.event("recording", "recording_capture_warmed", fields: ["countdown_seconds": String(countdownSeconds)])
                    let completed = await CaptureCountdownPresenter.shared.runIfNeeded(
                        seconds: countdownSeconds,
                        displayID: displayID
                    )
                    guard isStarting(session: session) else { return }
                    guard completed else {
                        AppLog.event("recording", "recording_warm_start_cancelled")
                        deleteRecording()
                        return
                    }
                }

                var cameraStarted = false
                if let cameraID = options.cameraDeviceID {
                    cameraStarted = await CameraRecordingManager.shared.start(
                        outputURL: session.cameraURL,
                        deviceID: cameraID,
                        displayID: targetDisplayID
                    )
                    guard isStarting(session: session) else { return }
                    if !cameraStarted {
                        Self.presentInputWarnings([
                            "The selected camera could not start. The screen and selected audio will still be recorded."
                        ])
                    }
                } else {
                    await CameraRecordingManager.shared.cancel()
                    guard isStarting(session: session) else { return }
                }

                if let target {
                    pointerActivityRecorder.start(mapping: target.inputMapping, tracksDynamicGeometry: target.tracksDynamicGeometry)
                    keystrokeRecorder.start()
                }

                if warmsCapture {
                    writer.resume()
                    TeleprompterController.shared.setPaused(false)
                } else if let target {
                    try await capture.startCapture(filter: target.filter, configuration: target.configuration)
                    guard isStarting(session: session) else { return }
                    startWindowTracking(source: source, target: target, options: options, session: session)
                }
                var recordingStart = Date()
                if let deviceScreen {
                    let firstFrame = try await deviceScreen.begin(capture)
                    let elapsed = CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()), firstFrame)
                    recordingStart = Date().addingTimeInterval(-max(0, elapsed.seconds))
                    guard isStarting(session: session) else { return }
                }

                manifest = CaptureManifest()
                manifest.pixelWidth = width
                manifest.pixelHeight = height
                manifest.pixelScale = target?.pointPixelScale ?? 1
                manifest.sourceDisplayID = target?.displayID
                manifest.pointerSynthesized = target != nil
                manifest.pressEffectsBaked = false
                manifest.pressEffectsEnabled = true
                manifest.includesSystemAudio = options.capturesSystemAudio
                manifest.includesMicrophone = options.microphoneDeviceID != nil
                manifest.source = source.captureSource
                expectsCameraTrack = cameraStarted
                AppLog.event("recording", "recording_inputs_started", fields: [
                    "camera": String(cameraStarted),
                    "microphone": String(manifest.includesMicrophone),
                    "system_audio": String(manifest.includesSystemAudio)
                ])

                startedAt = recordingStart
                pausedAt = nil
                accumulatedPauseDuration = 0
                elapsedTime = 0
                state = .recording
                AppLog.event("recording", "recording_timer_started")
                beginActivity()
                startTimer()
            } catch {
                await finishFailedStart(error: error)
            }
        }
    }

    func waitForRecordingStart() async -> Bool {
        guard let startupTask else { return false }
        await withTaskCancellationHandler {
            await startupTask.value
        } onCancel: {
            startupTask.cancel()
        }
        return !Task.isCancelled && state == .recording
    }

    func stopRecording() {
        AppLog.event("recording", "recording_stop_requested", fields: ["state": String(describing: state)])
        guard state == .recording || state == .paused else { return }
        finishAction = .preview
        stopCaptureAndFinish()
    }

    func stopRecordingAndWait() async throws -> RecordingSession {
        guard state == .recording || state == .paused || state == .finishing else {
            throw AutomationError.message("No active recording to stop.")
        }
        if state == .recording || state == .paused {
            stopRecording()
        }
        let waiterID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if state == .idle {
                    continuation.resume(throwing: AutomationError.message("The recording finished before waiting began."))
                    return
                }
                stopWaiters[waiterID] = continuation
            }
        } onCancel: {
            Task { @MainActor in
                if let continuation = ScreenRecordingManager.shared.stopWaiters.removeValue(forKey: waiterID) {
                    continuation.resume(throwing: CancellationError())
                }
            }
        }
    }

    private func resolveStopWaiters(_ result: Result<RecordingSession, Error>) {
        guard !stopWaiters.isEmpty else { return }
        let waiters = stopWaiters
        stopWaiters.removeAll()
        for continuation in waiters.values {
            continuation.resume(with: result)
        }
    }

    func pauseRecording() {
        guard state == .recording else { return }

        RecordingPenPresenter.shared.setPaused(true)
        inputTiming.pause(at: CMClockGetTime(CMClockGetHostTimeClock()).seconds)
        writer.pause()
        pointerActivityRecorder.pause()
        keystrokeRecorder.pause()
        CameraRecordingManager.shared.pause()
        TeleprompterController.shared.setPaused(true)
        pausedAt = Date()
        state = .paused
        AppLog.event("recording", "recording_timer_paused", fields: ["elapsed": String(describing: formattedElapsedTime)])
        updateElapsedTime()
    }

    func resumeRecording() {
        guard state == .paused else { return }

        if let pausedAt {
            accumulatedPauseDuration += Date().timeIntervalSince(pausedAt)
        }

        self.pausedAt = nil
        RecordingPenPresenter.shared.setPaused(false)
        inputTiming.resume(at: CMClockGetTime(CMClockGetHostTimeClock()).seconds)
        writer.resume()
        pointerActivityRecorder.resume()
        keystrokeRecorder.resume()
        CameraRecordingManager.shared.resume()
        TeleprompterController.shared.setPaused(false)
        state = .recording
        updateElapsedTime()
        AppLog.event("recording", "recording_timer_resumed", fields: ["elapsed": String(describing: formattedElapsedTime)])
    }

    func restartRecording() {
        AppLog.event("recording", "recording_restart_requested", fields: ["state": String(describing: state)])
        guard state == .recording || state == .paused else { return }
        finishAction = .restart
        stopCaptureAndFinish()
    }

    func deleteRecording() {
        AppLog.event("recording", "recording_discard_requested", fields: ["state": String(describing: state)])
        guard state != .finishing else {
            AppLog.event("recording", "recording_discard_ignored", fields: ["reason": "recording_already_finishing"])
            return
        }
        guard state != .idle else {
            RecordingControlPresenter.shared.hide()
            RecordingAreaHighlightPresenter.shared.hide()
            return
        }

        finishAction = .discard
        stopCaptureAndFinish()
    }

    func finishForTermination(completion: @escaping (RecordingSession?) -> Void) {
        guard state != .idle else {
            completion(nil)
            return
        }

        terminationCompletion = completion
        guard state != .finishing else {
            AppLog.event("recording", "recording_termination_waiting_for_finish", fields: ["action": finishAction.rawValue])
            return
        }
        finishAction = .terminate
        stopCaptureAndFinish()
    }

    private static func playableDuration(of url: URL) async -> TimeInterval? {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty,
              let duration = try? await asset.load(.duration) else {
            return nil
        }
        let seconds = CMTimeGetSeconds(duration)
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    private func stopCaptureAndFinish() {
        guard !isStopping else { return }

        isStopping = true
        state = .finishing
        writer.pause()
        CameraRecordingManager.shared.pause()
        TeleprompterController.shared.setPaused(true)
        RecordingAreaHighlightPresenter.shared.hide()
        if finishAction == .preview, startedAt != nil, let session {
            onBeginFinishingRecording?(session)
        }
        let startupTask = startupTask
        startupTask?.cancel()
        let windowTrackingTask = windowTrackingTask
        windowTrackingTask?.cancel()
        self.windowTrackingTask = nil
        RecordingPenPresenter.shared.setPaused(true)
        timer?.invalidate()
        pointerActivityRecorder.stop()
        keystrokeRecorder.stop()

        Task {
            await startupTask?.value
            await windowTrackingTask?.value
            await deviceScreen?.stop()
            deviceScreen = nil
            do {
                try await capture.stopCapture()
            } catch {
                AppLog.event("recording", "recording_capture_stop_failed", fields: ["error": AppLog.error(error)])
            }
            RecordingAreaHighlightPresenter.shared.hide()

            if startedAt == nil {
                let completion = terminationCompletion
                terminationCompletion = nil
                if let session, finishAction == .discard {
                    onFailFinishingRecording?(session, "The recording was discarded.")
                }
                await CameraRecordingManager.shared.cancel()
                await writer.cancel()
                RecordingPenPresenter.shared.finish()
                if let warning = await RecordingFocusController.shared.restore() {
                    Self.presentInputWarnings([warning])
                }
                if let session { RecordingSessionStore.trashSession(session, reason: "stopped_before_capture") }
                cleanupAfterRecording()
                RecordingControlPresenter.shared.hide()
                resolveStopWaiters(.failure(AutomationError.message(finishAction == .discard ? "The recording was discarded." : "The recording was stopped before capture began.")))
                completion?(nil)
                return
            }
            let cameraResult = await CameraRecordingManager.shared.stop()
            var result = await writer.finishWriting()
            if result.error != nil, result.fileIsUsable, let url = result.url {
                let playableDuration = await Self.playableDuration(of: url)
                AppLog.event("recording", "recording_writer_error_file_checked", fields: [
                    "error": result.error.map(AppLog.error) ?? "none",
                    "playable_duration": playableDuration.map { String(format: "%.2f", $0) } ?? "unplayable"
                ])
                result.duration = playableDuration ?? 0
            }
            RecordingPenPresenter.shared.finish()
            let focusWarning = await RecordingFocusController.shared.restore()
            finalizeSession(result: result, cameraResult: cameraResult, focusWarning: focusWarning)
        }
    }

    private func finalizeSession(
        result: ScreenRecordingWriterResult,
        cameraResult: CameraRecordingResult?,
        focusWarning: String?
    ) {
        let endedEarly = errorMessage != nil || result.error != nil
        let action = finishAction
        let restartSource = currentSource
        let restartDisplayID = displayID
        let session = session
        let terminationCompletion = terminationCompletion
        self.terminationCompletion = nil
        var saveWarnings = [focusWarning].compactMap { $0 }

        if let session, result.fileIsUsable {
            manifest.duration = result.duration
            if expectsCameraTrack && cameraResult == nil {
                saveWarnings.append("The camera started but no usable webcam video was saved.")
            }
            if manifest.includesMicrophone && !result.writtenAudio.contains(.microphone) {
                manifest.includesMicrophone = false
                saveWarnings.append("The microphone was enabled but no microphone audio was saved.")
            }
            if manifest.includesSystemAudio && !result.writtenAudio.contains(.system) {
                manifest.includesSystemAudio = false
                saveWarnings.append("System audio was enabled but no system audio was saved.")
            }
            AppLog.event("recording", "recording_inputs_saved", fields: [
                "camera": String(cameraResult != nil),
                "microphone": String(manifest.includesMicrophone),
                "system_audio": String(manifest.includesSystemAudio)
            ])
            if let cameraResult, let sessionStart = result.sessionStartUptime {
                manifest.cameraLeadIn = inputTiming.cameraLeadIn(camera: cameraResult.firstFrameUptime, screen: sessionStart)
                manifest.cameraWidth = cameraResult.pixelWidth
                manifest.cameraHeight = cameraResult.pixelHeight
            }
            if recordsDeviceScreen {
                do { try session.writePointerCapture(PointerCaptureFile()) }
                catch { saveWarnings.append("Could not save the empty device input timeline.") }
            } else if let sessionStart = result.sessionStartUptime {
                var capture = pointerActivityRecorder.finish(sessionStartUptime: sessionStart, duration: result.duration)
                capture.keystrokes = keystrokeRecorder.finish(
                    sessionStartUptime: sessionStart,
                    duration: result.duration
                )
                do {
                    try session.writePointerCapture(capture)
                } catch {
                    AppLog.event("recording", "failed_to_save_recording_input_timeline", fields: ["error": AppLog.error(error)])
                    saveWarnings.append(
                        "The screen footage was saved, but its cursor and click data could not be saved."
                    )
                }
            } else {
                saveWarnings.append(
                    "The screen footage was saved, but its cursor timeline could not be aligned to the video."
                )
            }
            do {
                try session.writeCaptureManifest(manifest)
            } catch {
                AppLog.event("recording", "failed_to_save_recording_manifest", fields: ["error": AppLog.error(error)])
                saveWarnings.append(
                    "The screen footage was saved, but some Studio metadata could not be saved."
                )
            }
        }

        cleanupAfterRecording()

        AppLog.event("recording", "recording_finished", fields: [
            "action": action.rawValue,
            "file_usable": String(result.fileIsUsable),
            "duration": String(format: "%.2f", result.duration),
            "error": result.error.map(AppLog.error) ?? "none",
            "session": session?.directoryURL.lastPathComponent ?? "none"
        ])

        guard let session, result.fileIsUsable else {
            if let session {
                RecordingSessionStore.trashSession(session, reason: "unusable_file")
            }
            errorMessage = result.error?.localizedDescription
                ?? "The recording file couldn\u{2019}t be finished."
            if action == .preview, let session {
                onFailFinishingRecording?(session, "The recording file couldn’t be finished.")
            }
            RecordingControlPresenter.shared.hide()
            RecordingAreaHighlightPresenter.shared.hide()
            if let terminationCompletion {
                terminationCompletion(nil)
            } else if action != .discard, let errorMessage {
                AppAlerts.recordingNotSaved(message: errorMessage).runModal()
            }
            resolveStopWaiters(.failure(AutomationError.message(errorMessage ?? "The recording file couldn’t be finished.")))
            return
        }

        if !saveWarnings.isEmpty {
            let warning = saveWarnings.joined(separator: "\n\n")
            errorMessage = [errorMessage, warning]
                .compactMap { $0 }
                .joined(separator: "\n\n")
        }

        if let error = result.error {
            let warning = AppAlerts.recordingStoppedMessage(error: error)
            errorMessage = [errorMessage, warning]
                .compactMap { $0 }
                .joined(separator: "\n\n")
        }

        switch action {
        case .preview:
            RecordingControlPresenter.shared.hide()
            RecordingAreaHighlightPresenter.shared.hide()
            if let errorMessage, terminationCompletion == nil {
                let alert = endedEarly
                    ? AppAlerts.recordingEndedEarly(message: errorMessage)
                    : AppAlerts.recordingSavedWithWarnings(message: errorMessage)
                alert.runModal()
            }
            resolveStopWaiters(.success(session))
            onFinishRecording?(session, restartDisplayID)
            terminationCompletion?(nil)
        case .discard:
            onFailFinishingRecording?(session, "The recording was discarded.")
            RecordingSessionStore.trashSession(session, reason: "discarded")
            RecordingControlPresenter.shared.hide()
            RecordingAreaHighlightPresenter.shared.hide()
            resolveStopWaiters(.failure(AutomationError.message("The recording was discarded.")))
            terminationCompletion?(nil)
        case .restart:
            RecordingSessionStore.trashSession(session, reason: "restarted")
            resolveStopWaiters(.failure(AutomationError.message("The recording was restarted.")))
            if let terminationCompletion {
                RecordingControlPresenter.shared.hide()
                RecordingAreaHighlightPresenter.shared.hide()
                terminationCompletion(nil)
            } else if let restartSource {
                startRecording(source: restartSource)
            }
        case .terminate:
            RecordingControlPresenter.shared.hide()
            RecordingAreaHighlightPresenter.shared.hide()
            resolveStopWaiters(.success(session))
            terminationCompletion?(session)
        }
    }

    private func handleCaptureError(_ error: Error) {
        guard state == .recording || state == .paused || state == .starting else { return }

        if state == .starting {
            errorMessage = "Screen recording failed to start: \(error.localizedDescription)"
            finishAction = .discard
        } else {
            errorMessage = AppAlerts.recordingStoppedMessage(error: error)
            finishAction = .preview
        }
        stopCaptureAndFinish()
    }

    private func handleWriterFailure(_ error: Error) {
        if state == .starting {
            handleCaptureError(error)
            return
        }
        guard state == .recording || state == .paused else { return }

        errorMessage = AppAlerts.recordingStoppedMessage(error: error)
        finishAction = .preview
        terminationCompletion = nil
        stopCaptureAndFinish()
    }

    private func finishFailedStart(error: Error) async {
        guard !isStopping else { return }
        isStopping = true
        await deviceScreen?.stop()
        deviceScreen = nil
        try? await capture.stopCapture()
        await writer.cancel()
        await CameraRecordingManager.shared.cancel()
        pointerActivityRecorder.stop()
        RecordingAreaHighlightPresenter.shared.hide()
        RecordingPenPresenter.shared.finish()
        if let session {
            RecordingSessionStore.trashSession(session, reason: "start_failed")
        }
        let focusWarning = await RecordingFocusController.shared.restore()
        cleanupAfterRecording()
        errorMessage = "Failed to start screen recording: \(error.localizedDescription)"
        RecordingControlPresenter.shared.hide()
        RecordingAreaHighlightPresenter.shared.hide()
        if let focusWarning { Self.presentInputWarnings([focusWarning]) }
        resolveStopWaiters(.failure(AutomationError.message(errorMessage ?? "Failed to start screen recording.")))
        Self.presentStartFailureAlert(error: error)
    }

    private func isStarting(session: RecordingSession) -> Bool {
        state == .starting && !isStopping && !Task.isCancelled && self.session == session
    }

    private static func resolveCaptureOptions(
        _ requested: ScreenRecordingCaptureOptions
    ) async -> (ScreenRecordingCaptureOptions, [String]) {
        var resolved = requested
        var warnings: [String] = []

        if let microphoneID = requested.microphoneDeviceID {
            if RecordingDeviceCatalog.microphone(withID: microphoneID) == nil {
                resolved.microphoneDeviceID = nil
                UpshotPreferences.recordingMicrophoneDeviceID = ""
                warnings.append("The selected microphone is no longer available, so it was turned off.")
            } else if !(await RecordingInputAuthorization.requestAccess(for: .microphone)) {
                resolved.microphoneDeviceID = nil
                UpshotPreferences.recordingMicrophoneDeviceID = ""
                warnings.append("Microphone access is not allowed, so this recording will not include narration.")
            }
        }

        if let cameraID = requested.cameraDeviceID {
            if RecordingDeviceCatalog.camera(withID: cameraID) == nil {
                resolved.cameraDeviceID = nil
                UpshotPreferences.recordingCameraDeviceID = ""
                warnings.append("The selected camera is no longer available, so it was turned off.")
            } else if !(await RecordingInputAuthorization.requestAccess(for: .camera)) {
                resolved.cameraDeviceID = nil
                UpshotPreferences.recordingCameraDeviceID = ""
                warnings.append("Camera access is not allowed, so this recording will not include a camera bubble.")
            }
        }

        return (resolved, warnings)
    }

    private static func presentInputWarnings(_ warnings: [String]) {
        guard !warnings.isEmpty else { return }
        AppAlerts.recordingInputsUnavailable(warnings: warnings).runModal()
    }

    private static func ensureScreenCapturePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        if CGRequestScreenCaptureAccess() {
            return true
        }

        if AppAlerts.screenRecordingPermission.runModal() == .openSystemSettings,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        return false
    }

    private static func presentStartFailureAlert(error: Error) {
        AppAlerts.recordingStartFailed(error: error).runModal()
    }

    private func beginActivity() {
        endActivity()
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "Screen recording in progress"
        )
    }

    private func endActivity() {
        if let activityToken {
            ProcessInfo.processInfo.endActivity(activityToken)
        }
        activityToken = nil
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in
            Task { @MainActor in
                ScreenRecordingManager.shared.updateElapsedTime()
                RecordingPenPresenter.shared.updateGeometry()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func updateElapsedTime() {
        guard let startedAt else {
            elapsedTime = 0
            return
        }

        let pauseDuration: TimeInterval
        if state == .paused, let pausedAt {
            pauseDuration = accumulatedPauseDuration + Date().timeIntervalSince(pausedAt)
        } else {
            pauseDuration = accumulatedPauseDuration
        }

        elapsedTime = max(0, Date().timeIntervalSince(startedAt) - pauseDuration)
    }

    private func cleanupAfterRecording() {
        startupTask = nil
        windowTrackingTask?.cancel()
        windowTrackingTask = nil
        RecordingPenPresenter.shared.finish()
        RecordingAreaHighlightPresenter.shared.hide()
        timer?.invalidate()
        timer = nil
        capture.onVideoFrame = nil
        capture.onAudioSample = nil
        capture.onError = nil
        writer.onFailure = nil
        pointerActivityRecorder.stop()
        keystrokeRecorder.stop()
        TeleprompterController.shared.endRecordingSession()
        endActivity()
        session = nil
        displayID = nil
        currentSource = nil
        expectsCameraTrack = false
        inputTiming = RecordingInputTiming()
        startedAt = nil
        pausedAt = nil
        accumulatedPauseDuration = 0
        finishAction = .preview
        isStopping = false
        state = .idle
        AppLog.event("recording", "recording_timer_cleared")
    }

    private func startWindowTracking(
        source: ScreenRecordingSource,
        target: ScreenRecordingCaptureTarget,
        options: ScreenRecordingCaptureOptions,
        session: RecordingSession
    ) {
        guard case .window(let selectedWindow) = source.kind else { return }
        windowTrackingTask?.cancel()
        windowTrackingTask = Task { [weak self] in
            var previousDisplayID = target.displayID
            var previousSourceRect = target.configuration.sourceRect
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(500))
                    let content = try await ScreenRecordingCapture.availableContent()
                    guard let self, !Task.isCancelled, !self.isStopping, self.session == session else { return }
                    guard let window = content.windows.first(where: { $0.windowID == selectedWindow.windowID }) else {
                        AppLog.event("recording", "recording_window_unavailable", fields: ["window_id": String(selectedWindow.windowID)])
                        if self.state == .starting {
                            self.deleteRecording()
                        } else {
                            self.stopRecording()
                        }
                        return
                    }
                    let updated = try Self.captureTarget(
                        for: ScreenRecordingSource(kind: .window(window)),
                        content: content,
                        options: options
                    )
                    let displayChanged = updated.displayID != previousDisplayID
                    guard displayChanged || updated.configuration.sourceRect != previousSourceRect else { continue }
                    updated.configuration.width = target.width
                    updated.configuration.height = target.height
                    try await self.capture.updateCapture(
                        filter: displayChanged ? updated.filter : nil,
                        configuration: updated.configuration
                    )
                    guard !Task.isCancelled, !self.isStopping, self.session == session else { return }
                    previousDisplayID = updated.displayID
                    previousSourceRect = updated.configuration.sourceRect
                    self.displayID = updated.displayID
                    AppLog.event("recording", "recording_window_crop_updated", fields: [
                        "window_id": String(selectedWindow.windowID),
                        "display_id": updated.displayID.map { String($0) } ?? "unavailable",
                        "display_changed": String(displayChanged),
                        "source_rect": NSStringFromRect(previousSourceRect)
                    ])
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    AppLog.event("recording", "recording_window_tracking_failed", fields: ["error": AppLog.error(error)])
                }
            }
        }
    }

    private static func captureTarget(
        for source: ScreenRecordingSource,
        content: SCShareableContent,
        options: ScreenRecordingCaptureOptions
    ) throws -> ScreenRecordingCaptureTarget {
        let filter: SCContentFilter
        let sourceSize: CGSize
        var sourceRect: CGRect?
        let captureRect: CGRect
        let displayID: CGDirectDisplayID?
        let tracksDynamicGeometry: Bool
        let includesAppWindows = PreviewWindowCaptureExclusion.includesAppWindowsInCaptures

        switch source.kind {
        case .device: throw DeviceScreenError.unavailable
        case .fullscreen(let display):
            let freshDisplay = content.displays.first(where: { $0.displayID == display.displayID }) ?? display
            filter = ScreenRecordingCapture.displayFilter(
                display: freshDisplay,
                content: content,
                includesAppWindows: includesAppWindows
            )
            sourceSize = CGSize(width: freshDisplay.width, height: freshDisplay.height)
            let bounds = CGDisplayBounds(freshDisplay.displayID)
            captureRect = bounds.isEmpty ? freshDisplay.frame : bounds
            displayID = freshDisplay.displayID
            tracksDynamicGeometry = false
        case .window(let window):
            guard let freshWindow = content.windows.first(where: { $0.windowID == window.windowID }),
                  let display = Self.captureDisplay(for: freshWindow.frame, displays: content.displays) else {
                throw NSError(domain: "UpshotRecording", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "The selected window is no longer available on a display."
                ])
            }
            filter = ScreenRecordingCapture.displayFilter(
                display: display,
                content: content,
                includesAppWindows: includesAppWindows
            )
            let visibleRect = freshWindow.frame.intersection(display.frame)
            let mappedSourceRect = Self.sourceRect(
                forAppKitSelectionRect: Self.quartzRect(fromAppKitRect: visibleRect),
                screenFrame: ActiveDisplayResolver.screen(for: display.displayID)?.frame
                    ?? Self.quartzRect(fromAppKitRect: display.frame),
                contentRect: filter.contentRect
            )
            sourceRect = mappedSourceRect
            sourceSize = mappedSourceRect.size
            captureRect = visibleRect
            displayID = display.displayID
            tracksDynamicGeometry = true
        case .area(let display, let rect):
            let freshDisplay = content.displays.first(where: { $0.displayID == display.displayID }) ?? display
            filter = ScreenRecordingCapture.displayFilter(
                display: freshDisplay,
                content: content,
                includesAppWindows: includesAppWindows
            )
            let mappedSourceRect = Self.sourceRect(
                forAppKitSelectionRect: rect,
                screenFrame: ActiveDisplayResolver.screen(for: freshDisplay.displayID)?.frame,
                contentRect: filter.contentRect
            )
            sourceRect = mappedSourceRect
            sourceSize = mappedSourceRect.size
            captureRect = Self.quartzRect(fromAppKitRect: rect)
            displayID = freshDisplay.displayID
            tracksDynamicGeometry = false
        }

        let scaleFactor = max(1, CGFloat(filter.pointPixelScale))
        let pixelWidth = max(2, Int((sourceSize.width * scaleFactor).rounded(.toNearestOrAwayFromZero)))
        let pixelHeight = max(2, Int((sourceSize.height * scaleFactor).rounded(.toNearestOrAwayFromZero)))
        let width = tracksDynamicGeometry ? pixelWidth & ~1 : pixelWidth
        let height = tracksDynamicGeometry ? pixelHeight & ~1 : pixelHeight
        let configuration = ScreenRecordingCapture.buildConfiguration(
            width: width,
            height: height,
            sourceRect: sourceRect,
            options: options
        )
        let inputMapping = RecordingInputMapping(
            captureRect: captureRect,
            pixelWidth: width,
            pixelHeight: height
        )
        return ScreenRecordingCaptureTarget(
            filter: filter,
            configuration: configuration,
            width: width,
            height: height,
            displayID: displayID,
            pointPixelScale: Double(scaleFactor),
            tracksDynamicGeometry: tracksDynamicGeometry,
            inputMapping: inputMapping
        )
    }

    private static func captureDisplay(for frame: CGRect, displays: [SCDisplay]) -> SCDisplay? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        let midpoint = CGPoint(x: frame.midX, y: frame.midY)
        return displays.first { $0.frame.contains(midpoint) }
            ?? displays.filter { $0.frame.intersects(frame) }.max {
                let lhs = $0.frame.intersection(frame)
                let rhs = $1.frame.intersection(frame)
                return lhs.width * lhs.height < rhs.width * rhs.height
            }
    }

    private static func quartzRect(fromAppKitRect rect: CGRect) -> CGRect {
        let mainDisplayHeight = CGDisplayBounds(CGMainDisplayID()).height
        return CGRect(
            x: rect.minX,
            y: mainDisplayHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    private static func sourceRect(
        forAppKitSelectionRect selectionRect: CGRect,
        screenFrame: CGRect?,
        contentRect: CGRect
    ) -> CGRect {
        guard let screenFrame,
              screenFrame.width > 0,
              screenFrame.height > 0,
              contentRect.width > 0,
              contentRect.height > 0 else {
            return clamped(selectionRect, to: contentRect)
        }

        let minLocalX = min(max(selectionRect.minX - screenFrame.minX, 0), screenFrame.width)
        let maxLocalX = min(max(selectionRect.maxX - screenFrame.minX, 0), screenFrame.width)
        let minLocalY = min(max(selectionRect.minY - screenFrame.minY, 0), screenFrame.height)
        let maxLocalY = min(max(selectionRect.maxY - screenFrame.minY, 0), screenFrame.height)

        let scaleX = contentRect.width / screenFrame.width
        let scaleY = contentRect.height / screenFrame.height
        let sourceX = contentRect.minX + minLocalX * scaleX
        let sourceY = contentRect.minY + (screenFrame.height - maxLocalY) * scaleY
        let sourceWidth = max(1, (maxLocalX - minLocalX) * scaleX)
        let sourceHeight = max(1, (maxLocalY - minLocalY) * scaleY)

        return clamped(
            CGRect(x: sourceX, y: sourceY, width: sourceWidth, height: sourceHeight),
            to: contentRect
        )
    }

    private static func clamped(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else {
            return .zero
        }

        let width = min(max(rect.width, 1), bounds.width)
        let height = min(max(rect.height, 1), bounds.height)
        let minX = min(max(rect.minX, bounds.minX), bounds.maxX - width)
        let minY = min(max(rect.minY, bounds.minY), bounds.maxY - height)
        let maxX = minX + width
        let maxY = minY + height

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

private struct ScreenRecordingCaptureTarget {
    let filter: SCContentFilter
    let configuration: SCStreamConfiguration
    let width: Int
    let height: Int
    let displayID: CGDirectDisplayID?
    let pointPixelScale: Double
    let tracksDynamicGeometry: Bool
    let inputMapping: RecordingInputMapping
}

nonisolated enum ScreenRecordingAudioKind: Sendable {
    case system
    case microphone
}

nonisolated final class ScreenRecordingCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private var stream: SCStream?
    private var streamHasAudio = false
    private var streamHasMicrophone = false
    private let videoQueue = DispatchQueue(label: "com.upshot.screen-recording.video", qos: .userInteractive)
    private let audioQueue = DispatchQueue(label: "com.upshot.screen-recording.audio", qos: .userInteractive)

    var onVideoFrame: ((CMSampleBuffer) -> Bool)?
    var onAudioSample: ((CMSampleBuffer, ScreenRecordingAudioKind) -> Void)?
    var onError: ((Error) -> Void)?

    static func availableContent() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    func startCapture(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws {
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
        streamHasAudio = configuration.capturesAudio
        streamHasMicrophone = configuration.captureMicrophone
        if streamHasAudio {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        }
        if streamHasMicrophone {
            try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: audioQueue)
        }
        try await stream.startCapture()
        self.stream = stream
    }

    func stopCapture() async throws {
        guard let stream else { return }
        self.stream = nil
        defer {
            try? stream.removeStreamOutput(self, type: .screen)
            if streamHasAudio {
                try? stream.removeStreamOutput(self, type: .audio)
            }
            if streamHasMicrophone {
                try? stream.removeStreamOutput(self, type: .microphone)
            }
        }
        try await stream.stopCapture()
    }

    func updateCapture(filter: SCContentFilter?, configuration: SCStreamConfiguration) async throws {
        guard let stream else { throw CancellationError() }
        if let filter {
            try await stream.updateContentFilter(filter)
        }
        try Task.checkCancellation()
        try await stream.updateConfiguration(configuration)
    }

    @MainActor static func displayFilter(
        display: SCDisplay,
        content: SCShareableContent,
        includesAppWindows: Bool
    ) -> SCContentFilter {
        let excludedApps = includesAppWindows
            ? []
            : content.applications.filter { application in
                application.bundleIdentifier == Bundle.main.bundleIdentifier
            }

        if includesAppWindows {
            let excludedWindowIDs = RecordingAreaHighlightPresenter.shared.windowIDs
                .union(RecordingPenPresenter.shared.windowIDs)
                .union(RecordingBarPresenter.shared.recordingWindowIDs)
            return SCContentFilter(
                display: display,
                excludingWindows: content.windows.filter { excludedWindowIDs.contains($0.windowID) }
            )
        }
        return SCContentFilter(
            display: display,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )
    }

    static func buildConfiguration(
        width: Int,
        height: Int,
        sourceRect: CGRect?,
        options: ScreenRecordingCaptureOptions
    ) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        if let sourceRect {
            configuration.sourceRect = sourceRect
        }
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.showMouseClicks = false
        configuration.capturesAudio = options.capturesSystemAudio
        if options.capturesSystemAudio {
            configuration.excludesCurrentProcessAudio = true
        }
        configuration.captureMicrophone = options.microphoneDeviceID != nil
        if let microphoneDeviceID = options.microphoneDeviceID {
            configuration.microphoneCaptureDeviceID = microphoneDeviceID
        }
        return configuration
    }

    nonisolated func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }

        switch type {
        case .screen:
            if let status = Self.frameStatus(for: sampleBuffer),
               status == .blank || status == .suspended || status == .stopped {
                return
            }
            _ = onVideoFrame?(sampleBuffer)
        case .audio:
            onAudioSample?(sampleBuffer, .system)
        case .microphone:
            onAudioSample?(sampleBuffer, .microphone)
        @unknown default:
            break
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        onError?(error)
    }

    private static func frameStatus(for sampleBuffer: CMSampleBuffer) -> SCFrameStatus? {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(
            sampleBuffer,
            createIfNecessary: false
        ) as? [[SCStreamFrameInfo: Any]],
              let rawValue = attachments.first?[SCStreamFrameInfo.status] as? Int else {
            return nil
        }

        return SCFrameStatus(rawValue: rawValue)
    }
}

nonisolated struct ScreenRecordingWriterResult: Sendable {
    let url: URL?
    let error: Error?
    let sessionStartUptime: TimeInterval?
    var duration: TimeInterval
    let writtenAudio: Set<ScreenRecordingAudioKind>

    var fileIsUsable: Bool {
        url != nil && sessionStartUptime != nil && duration > 0.1
    }
}

nonisolated private final class ScreenRecordingWriter: @unchecked Sendable {
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var systemAudioInput: AVAssetWriterInput?
    private var microphoneInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private let writingQueue = DispatchQueue(label: "com.upshot.screen-recording.writer", qos: .userInitiated)
    private var outputURL: URL?
    private var isSessionStarted = false
    private var sessionStartTime: CMTime?
    private var isPaused = false
    private var pauseStartTime: CMTime?
    private var totalPauseDuration: CMTime = .zero
    private var latestAdjustedTime: CMTime = .zero
    private var hasWrittenVideo = false
    private var latestWrittenPixelBuffer: CVPixelBuffer?
    private var latestAudioTimes: [ScreenRecordingAudioKind: CMTime] = [:]
    private var latestResumeTime: CMTime?
    private var failureError: Error?
    private var didReportFailure = false
    private var latestScreenSample: SendableSampleBuffer?
    private var hasWrittenPen = false
    private var mapsPenToWindowContent = false

    var onFailure: ((Error) -> Void)?

    func setupWriter(
        outputURL: URL,
        videoWidth: Int,
        videoHeight: Int,
        mapsPenToWindowContent: Bool,
        includesSystemAudio: Bool,
        includesMicrophone: Bool
    ) throws {
        try? FileManager.default.removeItem(at: outputURL)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)

        let bitRate = max(20_000_000, videoWidth * videoHeight * 4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: videoWidth,
            AVVideoHeightKey: videoHeight,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate,
                AVVideoExpectedSourceFrameRateKey: 60,
                AVVideoMaxKeyFrameIntervalKey: 60
            ] as [String: Any]
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = true
        writer.add(input)

        var systemAudioInput: AVAssetWriterInput?
        if includesSystemAudio {
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: Self.audioSettings(channels: 2))
            audioInput.expectsMediaDataInRealTime = true
            writer.add(audioInput)
            systemAudioInput = audioInput
        }

        var microphoneInput: AVAssetWriterInput?
        if includesMicrophone {
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: Self.audioSettings(channels: 1))
            audioInput.expectsMediaDataInRealTime = true
            writer.add(audioInput)
            microphoneInput = audioInput
        }

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: videoWidth,
                kCVPixelBufferHeightKey as String: videoHeight
            ]
        )

        guard writer.startWriting() else {
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }

        writingQueue.sync {
            assetWriter = writer
            videoInput = input
            self.systemAudioInput = systemAudioInput
            self.microphoneInput = microphoneInput
            pixelBufferAdaptor = adaptor
            self.outputURL = outputURL
            self.mapsPenToWindowContent = mapsPenToWindowContent
            isSessionStarted = false
            sessionStartTime = nil
            isPaused = false
            pauseStartTime = nil
            totalPauseDuration = .zero
            latestAdjustedTime = .zero
            hasWrittenVideo = false
            latestWrittenPixelBuffer = nil
            latestAudioTimes = [:]
            latestResumeTime = nil
            failureError = nil
            didReportFailure = false
        }
    }

    private static func audioSettings(channels: Int) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: channels > 1 ? 192_000 : 96_000
        ]
    }

    func pause() {
        let requestedTime = CMClockGetTime(CMClockGetHostTimeClock())
        writingQueue.async { [weak self] in
            guard let self, !isPaused else { return }

            isPaused = true
            pauseStartTime = requestedTime
        }
    }

    func resume() {
        let requestedTime = CMClockGetTime(CMClockGetHostTimeClock())
        writingQueue.async { [weak self] in
            guard let self, isPaused else { return }

            isPaused = false
            if self.isSessionStarted, let pauseStartTime {
                totalPauseDuration = CMTimeAdd(totalPauseDuration, CMTimeSubtract(requestedTime, pauseStartTime))
            }
            latestResumeTime = requestedTime
            pauseStartTime = nil
        }
    }

    func refreshPenFrame() {
        let latest = writingQueue.sync { latestScreenSample }
        guard let latest else { return }
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var refreshed: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: latest.sampleBuffer,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleBufferOut: &refreshed
        ) == noErr, let refreshed else { return }
        writeVideoSample(refreshed)
    }

    @discardableResult
    func writeVideoSample(_ sampleBuffer: CMSampleBuffer) -> Bool {
        let sendableSampleBuffer = SendableSampleBuffer(sampleBuffer)
        return writingQueue.sync { [weak self, sendableSampleBuffer] in
            autoreleasepool {
                guard let self = self,
                      let videoInput = self.videoInput,
                      let pixelBufferAdaptor = self.pixelBufferAdaptor else {
                    return false
                }

                let sampleBuffer = sendableSampleBuffer.sampleBuffer
                guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return false }
                let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

                guard !self.isPaused else { return false }
                if let latestResumeTime = self.latestResumeTime, time < latestResumeTime { return false }

                // Pen refreshes must never reuse a frame captured while paused.
                self.latestScreenSample = sendableSampleBuffer

                if !self.isSessionStarted {
                    self.sessionStartTime = time
                    self.assetWriter?.startSession(atSourceTime: .zero)
                    self.isSessionStarted = true
                }

                let adjustedPTS = self.adjustedTime(time)
                guard adjustedPTS >= .zero, !self.hasWrittenVideo || adjustedPTS > self.latestAdjustedTime, self.checkWriterHealth() else { return false }
                guard videoInput.isReadyForMoreMediaData else { return false }

                let strokes = RecordingPenStrokeStore.shared.snapshot
                let composited: CVPixelBuffer
                do {
                    let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
                    let frame = attachments?.first
                    let contentRect = (frame?[.contentRect] as? NSDictionary).flatMap { CaptureRectangleDecoder.decode($0) }
                    let scale = (frame?[.scaleFactor] as? NSNumber)?.doubleValue ?? 1
                    let pixelContentRect = contentRect.map {
                        CGRect(x: $0.minX * scale, y: $0.minY * scale, width: $0.width * scale, height: $0.height * scale)
                    }
                    composited = try RecordingPenCompositor.composite(
                        pixelBuffer,
                        strokes: strokes,
                        pool: pixelBufferAdaptor.pixelBufferPool,
                        contentRect: self.mapsPenToWindowContent ? pixelContentRect : nil
                    )
                } catch {
                    self.failureError = error
                    if !self.didReportFailure {
                        self.didReportFailure = true
                        self.onFailure?(error)
                    }
                    AppLog.event("recording", "recording_live_pen_compositing_failed", fields: ["error": AppLog.error(error)])
                    return false
                }
                if pixelBufferAdaptor.append(composited, withPresentationTime: adjustedPTS) {
                    if !strokes.isEmpty, !self.hasWrittenPen {
                        self.hasWrittenPen = true
                        AppLog.event("recording", "recording_live_pen_pixels_written_to_screen_movie")
                    }
                    self.latestAdjustedTime = adjustedPTS
                    self.hasWrittenVideo = true
                    self.latestWrittenPixelBuffer = composited
                    return true
                } else {
                    _ = self.checkWriterHealth()
                    return false
                }
            }
        }
    }

    func writeAudioSample(_ sampleBuffer: CMSampleBuffer, kind: ScreenRecordingAudioKind) {
        let sendableSampleBuffer = SendableSampleBuffer(sampleBuffer)
        writingQueue.sync { [weak self, sendableSampleBuffer] in
            autoreleasepool {
                guard let self else { return }

                let input: AVAssetWriterInput?
                switch kind {
                case .system:
                    input = self.systemAudioInput
                case .microphone:
                    input = self.microphoneInput
                }
                guard let input, self.isSessionStarted, !self.isPaused else { return }

                let sampleBuffer = sendableSampleBuffer.sampleBuffer
                let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                if let latestResumeTime = self.latestResumeTime, time < latestResumeTime { return }
                let adjustedPTS = self.adjustedTime(time)
                if let latestAudioTime = self.latestAudioTimes[kind], adjustedPTS <= latestAudioTime { return }
                guard adjustedPTS >= .zero,
                      self.checkWriterHealth(),
                      input.isReadyForMoreMediaData,
                      let retimed = Self.retime(sampleBuffer, to: adjustedPTS) else {
                    return
                }
                if input.append(retimed) {
                    self.latestAudioTimes[kind] = adjustedPTS
                } else {
                    _ = self.checkWriterHealth()
                }
            }
        }
    }

    private func checkWriterHealth() -> Bool {
        guard let assetWriter else { return false }
        guard assetWriter.status == .failed else { return true }

        if failureError == nil {
            failureError = assetWriter.error ?? CocoaError(.fileWriteUnknown)
        }
        if !didReportFailure, let failureError {
            didReportFailure = true
            onFailure?(failureError)
        }
        return false
    }

    func finishWriting() async -> ScreenRecordingWriterResult {
        await withCheckedContinuation { continuation in
            writingQueue.async { [weak self] in
                guard let self, let assetWriter else {
                    continuation.resume(returning: ScreenRecordingWriterResult(
                        url: self?.outputURL,
                        error: nil,
                        sessionStartUptime: nil,
                        duration: 0, writtenAudio: []
                    ))
                    return
                }

                let url = self.outputURL
                let sessionStartUptime = self.sessionStartTime?.seconds
                let endTime = self.sessionEndTime()
                let duration = endTime.seconds
                let priorError = self.failureError
                let writtenAudio = Set(self.latestAudioTimes.keys)

                guard assetWriter.status == .writing else {
                    self.cleanup()
                    continuation.resume(returning: ScreenRecordingWriterResult(
                        url: url,
                        error: priorError ?? assetWriter.error,
                        sessionStartUptime: sessionStartUptime,
                        duration: duration, writtenAudio: writtenAudio
                    ))
                    return
                }

                if self.isSessionStarted {
                    self.appendClosingFrame(at: endTime)
                    assetWriter.endSession(atSourceTime: endTime)
                }
                self.videoInput?.markAsFinished()
                self.systemAudioInput?.markAsFinished()
                self.microphoneInput?.markAsFinished()
                assetWriter.finishWriting {
                    let error = priorError ?? (assetWriter.status == .completed ? nil : assetWriter.error)
                    self.cleanup()
                    continuation.resume(returning: ScreenRecordingWriterResult(
                        url: url,
                        error: error,
                        sessionStartUptime: sessionStartUptime,
                        duration: duration, writtenAudio: writtenAudio
                    ))
                }
            }
        }
    }

    func cancel() async {
        await withCheckedContinuation { continuation in
            writingQueue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }

                if let assetWriter, assetWriter.status == .writing {
                    assetWriter.cancelWriting()
                }
                if let outputURL {
                    try? FileManager.default.removeItem(at: outputURL)
                }
                cleanup()
                continuation.resume()
            }
        }
    }

    private func sessionEndTime() -> CMTime {
        guard isSessionStarted else { return latestAdjustedTime }
        let stopTime = pauseStartTime ?? CMClockGetTime(CMClockGetHostTimeClock())
        let latestAudioTime = latestAudioTimes.values.max() ?? .zero
        return CMTimeMaximum(adjustedTime(stopTime), CMTimeMaximum(latestAdjustedTime, latestAudioTime))
    }

    private func appendClosingFrame(at endTime: CMTime) {
        guard hasWrittenVideo,
              endTime > latestAdjustedTime,
              let latestWrittenPixelBuffer,
              let videoInput,
              let pixelBufferAdaptor,
              videoInput.isReadyForMoreMediaData,
              checkWriterHealth() else { return }
        if pixelBufferAdaptor.append(latestWrittenPixelBuffer, withPresentationTime: endTime) {
            AppLog.event("recording", "recording_closing_frame_written", fields: [
                "last_frame": String(format: "%.3f", latestAdjustedTime.seconds),
                "end": String(format: "%.3f", endTime.seconds)
            ])
            latestAdjustedTime = endTime
        } else {
            _ = checkWriterHealth()
        }
    }

    private func adjustedTime(_ originalTime: CMTime) -> CMTime {
        var adjusted = originalTime
        if let sessionStartTime {
            adjusted = CMTimeSubtract(adjusted, sessionStartTime)
        }
        if totalPauseDuration > .zero {
            adjusted = CMTimeSubtract(adjusted, totalPauseDuration)
        }
        return adjusted
    }

    private static func retime(_ sampleBuffer: CMSampleBuffer, to newPTS: CMTime) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(
            duration: CMSampleBufferGetDuration(sampleBuffer),
            presentationTimeStamp: newPTS,
            decodeTimeStamp: .invalid
        )
        var newBuffer: CMSampleBuffer?

        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleBufferOut: &newBuffer
        )
        return status == noErr ? newBuffer : nil
    }

    private func cleanup() {
        latestScreenSample = nil
        hasWrittenPen = false
        assetWriter = nil
        videoInput = nil
        systemAudioInput = nil
        microphoneInput = nil
        pixelBufferAdaptor = nil
        outputURL = nil
        isSessionStarted = false
        sessionStartTime = nil
        isPaused = false
        pauseStartTime = nil
        totalPauseDuration = .zero
        latestAdjustedTime = .zero
        hasWrittenVideo = false
        latestWrittenPixelBuffer = nil
        latestAudioTimes = [:]
        latestResumeTime = nil
        failureError = nil
        didReportFailure = false
    }
}

nonisolated private struct SendableSampleBuffer: @unchecked Sendable {
    let sampleBuffer: CMSampleBuffer

    init(_ sampleBuffer: CMSampleBuffer) {
        self.sampleBuffer = sampleBuffer
    }
}
