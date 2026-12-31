import AppKit
import AVFoundation
@preconcurrency import CoreMedia
import Observation
import QuartzCore

nonisolated struct CameraRecordingResult: Sendable {

    let firstFrameUptime: TimeInterval
    let pixelWidth: Int
    let pixelHeight: Int
}

nonisolated enum RecordingDeviceCatalog {
    static func cameras() -> [AVCaptureDevice] {
        guard !UpshotStorage.isRenderingStates else { return [] }
        return AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        ).devices
    }

    static func microphones() -> [AVCaptureDevice] {
        guard !UpshotStorage.isRenderingStates else { return [] }
        return AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone],
            mediaType: .audio,
            position: .unspecified
        ).devices
    }

    static func camera(withID uniqueID: String) -> AVCaptureDevice? {
        guard !uniqueID.isEmpty else { return nil }
        return cameras().first { $0.uniqueID == uniqueID }
    }

    static func microphone(withID uniqueID: String) -> AVCaptureDevice? {
        guard !uniqueID.isEmpty else { return nil }
        return microphones().first { $0.uniqueID == uniqueID }
    }
}

@MainActor
final class CameraRecordingManager {
    static let shared = CameraRecordingManager()

    private let engine = CameraCaptureEngine()
    private var previewPanel: NSPanel?
    private var activePreviewDisplayID: CGDirectDisplayID?
    private(set) var isRunning = false

    private(set) var isWriting = false
    private var activeDeviceID: String?

    private var previewTask: Task<Void, Never>?
    private var isStartingRecording = false

    private init() {}

    // Wait for any in-flight session start before shutting it down or switching
    // devices. AVFoundation can finish starting even after task cancellation.
    func updatePickerPreview(deviceID: String?) {
        guard !isWriting, !isStartingRecording else { return }
        let previous = previewTask
        previous?.cancel()
        previewTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            guard let deviceID, !deviceID.isEmpty,
                  RecordingBarPresenter.shared.isPickerVisible else {
                await stopPreview()
                return
            }
            let displayID = ActiveDisplayResolver.activeDisplayID(preferPointer: false)
            _ = await startPreview(deviceID: deviceID, displayID: displayID)
        }
    }

    private func startPreview(deviceID: String, displayID: CGDirectDisplayID?) async -> Bool {
        guard !isWriting else { return true }
        guard RecordingDeviceCatalog.camera(withID: deviceID) != nil else {
            AppLog.event("recording", "camera_preview_device_unavailable")
            await stopPreview()
            return false
        }

        // Only explicit device selection or recording startup requests permission.
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            AppLog.event("recording", "camera_preview_access_denied")
            await stopPreview()
            return false
        }

        if isRunning {
            if activeDeviceID == deviceID {
                showPreview(displayID: displayID)
                return true
            }
            await stopPreview()
        }
        guard !Task.isCancelled else { return false }

        do {
            try await engine.startSession(deviceID: deviceID)
        } catch {
            AppLog.event("recording", "camera_preview_start_failed", fields: ["error": AppLog.error(error)])
            return false
        }

        isRunning = true
        activeDeviceID = deviceID
        guard !Task.isCancelled else {
            await stopPreview()
            return false
        }
        showPreview(displayID: displayID)
        return true
    }

    private func stopPreview() async {
        guard isRunning, !isWriting else { return }
        isRunning = false
        activeDeviceID = nil
        hidePreview()
        await engine.stopSessionOnly()
    }

    func start(outputURL: URL, deviceID: String, displayID: CGDirectDisplayID?) async -> Bool {
        guard !isWriting else { return true }
        isStartingRecording = true
        defer { isStartingRecording = false }
        await previewTask?.value

        guard await startPreview(deviceID: deviceID, displayID: displayID) else { return false }

        do {
            try await engine.beginWriting(outputURL: outputURL)
        } catch {
            AppLog.event("recording", "camera_recording_start_failed", fields: ["error": AppLog.error(error)])
            isRunning = false
            activeDeviceID = nil
            hidePreview()
            await engine.stopSessionOnly()
            return false
        }

        isWriting = true
        return true
    }

    func pause() {
        guard isWriting else { return }
        engine.pause()
    }

    func resume() {
        guard isWriting else { return }
        engine.resume()
    }

    func stop() async -> CameraRecordingResult? {
        guard isWriting else {
            await cancel()
            return nil
        }
        isRunning = false
        isWriting = false
        activeDeviceID = nil
        hidePreview()
        return await engine.finish()
    }

    func cancel() async {
        previewTask?.cancel()
        await previewTask?.value
        guard isRunning else { return }
        isRunning = false
        isWriting = false
        activeDeviceID = nil
        hidePreview()
        await engine.cancel()
    }

    private func showPreview(displayID: CGDirectDisplayID?) {

        if previewPanel != nil, activePreviewDisplayID == displayID {
            return
        }
        hidePreview()

        let screen = ActiveDisplayResolver.screen(for: displayID) ?? NSScreen.main
        let frame = Self.previewFrame(visibleFrame: screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 800, height: 600))

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        PreviewWindowCaptureExclusion.shared.register(window: panel)

        let previewLayer = engine.makePreviewLayer()
        previewLayer.videoGravity = .resizeAspectFill
        let container = Self.previewContent(size: frame.size, layer: previewLayer)

        panel.contentView = container
        panel.orderFrontRegardless()
        previewPanel = panel
        activePreviewDisplayID = displayID
    }

    static func previewFrame(visibleFrame: CGRect) -> CGRect {
        let diameter: CGFloat = 160
        return CGRect(x: visibleFrame.maxX - diameter - 24, y: visibleFrame.minY + 24, width: diameter, height: diameter)
    }

    static func renderPreview(player: AVPlayer) -> NSView {
        precondition(UpshotStorage.isRenderingStates)
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        return previewContent(size: CGSize(width: 160, height: 160), layer: layer)
    }

    private static func previewContent(size: CGSize, layer: CALayer) -> NSView {
        let container = NSView(frame: CGRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.cornerRadius = size.width / 2
        container.layer?.masksToBounds = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor
        container.layer?.borderWidth = 1
        layer.frame = container.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        container.layer?.addSublayer(layer)
        return container
    }

    private func hidePreview() {
        previewPanel?.orderOut(nil)
        previewPanel = nil
        activePreviewDisplayID = nil
    }
}

nonisolated private final class CameraCaptureEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.upshot.camera.session", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "com.upshot.camera.video", qos: .userInitiated)
    private let writer = CameraMovieWriter()
    private var input: AVCaptureDeviceInput?
    private var output: AVCaptureVideoDataOutput?
    private var activeDevice: AVCaptureDevice?
    private var captureFrameRate: Double = 30

    func startSession(deviceID: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [self] in
                do {
                    guard let device = RecordingDeviceCatalog.camera(withID: deviceID) else {
                        throw CocoaError(.fileNoSuchFile)
                    }
                    if activeDevice?.uniqueID == deviceID, session.isRunning {
                        continuation.resume()
                        return
                    }
                    if input != nil { teardownSession() }
                    try configureSession(device: device)
                    activeDevice = device
                    session.startRunning()
                    guard session.isRunning else { throw CocoaError(.fileReadUnknown) }
                    continuation.resume()
                } catch {
                    teardownSession()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func beginWriting(outputURL: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [self] in
                guard let activeDevice, session.isRunning else {
                    continuation.resume(throwing: CocoaError(.fileWriteUnknown))
                    return
                }
                do {
                    let dimensions = CMVideoFormatDescriptionGetDimensions(activeDevice.activeFormat.formatDescription)
                    try writer.setup(
                        outputURL: outputURL,
                        width: Int(dimensions.width),
                        height: Int(dimensions.height),
                        frameRate: captureFrameRate
                    )
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func pause() {
        writer.pause()
    }

    func resume() {
        writer.resume()
    }

    func finish() async -> CameraRecordingResult? {
        await stopSession()
        return await writer.finish()
    }

    func cancel() async {
        await stopSession()
        await writer.cancel()
    }

    func stopSessionOnly() async {
        await stopSession()
    }

    func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        return layer
    }

    private func configureSession(device: AVCaptureDevice) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        } else {
            session.sessionPreset = .high
        }

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            throw CocoaError(.featureUnsupported)
        }
        session.addInput(input)
        self.input = input

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(output) else {
            throw CocoaError(.featureUnsupported)
        }
        session.addOutput(output)
        self.output = output

        try configureFrameRate(device: device)

        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }

    private func stopSession() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async { [self] in
                teardownSession()
                continuation.resume()
            }
        }
    }

    private func configureFrameRate(device: AVCaptureDevice) throws {
        let formats = device.formats.filter { format in
            format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 60 && $0.maxFrameRate >= 60 }
        }
        let preferred = formats.min { lhs, rhs in
            let left = CMVideoFormatDescriptionGetDimensions(lhs.formatDescription)
            let right = CMVideoFormatDescriptionGetDimensions(rhs.formatDescription)
            return abs(Int(left.width) - 1280) + abs(Int(left.height) - 720)
                < abs(Int(right.width) - 1280) + abs(Int(right.height) - 720)
        }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if let preferred {
            device.activeFormat = preferred
        }
        let currentDuration = device.activeVideoMinFrameDuration.seconds
        captureFrameRate = currentDuration.isFinite && currentDuration > 0 ? 1 / currentDuration : 30
        guard !device.isVideoFrameDurationLocked, !device.isFollowingExternalSyncDevice else {
            AppLog.event("recording", "camera_frame_rate_device_controlled", fields: ["fps": String(captureFrameRate)])
            return
        }
        if device.activeFormat.isAutoVideoFrameRateSupported { device.isAutoVideoFrameRateEnabled = false }
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        let frameRate: Double?
        if ranges.contains(where: { $0.minFrameRate <= 60 && $0.maxFrameRate >= 60 }) {
            frameRate = 60
        } else {
            frameRate = ranges.filter { $0.minFrameRate <= 60 }.map { min($0.maxFrameRate, 60) }.max()
        }
        if let frameRate, frameRate > 0 {
            let duration = frameRate == 60 ? CMTime(value: 1, timescale: 60)
                : ranges.first(where: { $0.maxFrameRate == frameRate })?.minFrameDuration
                    ?? CMTime(seconds: 1 / frameRate, preferredTimescale: 600_000)
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            captureFrameRate = 1 / duration.seconds
        }
        let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        AppLog.event("recording", "camera_capture_format_selected", fields: [
            "fps": String(captureFrameRate), "width": String(dimensions.width), "height": String(dimensions.height)
        ])
    }

    private func teardownSession() {
        if session.isRunning {
            session.stopRunning()
        }
        session.beginConfiguration()
        if let input {
            session.removeInput(input)
        }
        if let output {
            session.removeOutput(output)
        }
        session.commitConfiguration()
        input = nil
        output = nil
        activeDevice = nil
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        writer.writeVideoSample(sampleBuffer)
    }
}

nonisolated private final class CameraMovieWriter: @unchecked Sendable {
    private let writingQueue = DispatchQueue(label: "com.upshot.camera.writer", qos: .userInitiated)
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var outputURL: URL?
    private var isSessionStarted = false
    private var sessionStartTime: CMTime?
    private var isPaused = false
    private var pauseStartTime: CMTime?
    private var totalPauseDuration: CMTime = .zero
    private var latestResumeTime: CMTime?
    private var latestAppendedTime: CMTime?
    private var pixelWidth = 0
    private var pixelHeight = 0

    func setup(outputURL: URL, width: Int, height: Int, frameRate: Double) throws {
        try? FileManager.default.removeItem(at: outputURL)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)

        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(8_000_000, width * height * 6),
                AVVideoExpectedSourceFrameRateKey: frameRate
            ] as [String: Any]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = true
        writer.add(input)

        guard writer.startWriting() else {
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }

        writingQueue.sync {
            assetWriter = writer
            videoInput = input
            self.outputURL = outputURL
            isSessionStarted = false
            sessionStartTime = nil
            isPaused = false
            pauseStartTime = nil
            totalPauseDuration = .zero
            latestResumeTime = nil
            latestAppendedTime = nil
            pixelWidth = width
            pixelHeight = height
        }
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
            // Measuring between camera frames also removes an active frame on each resume.
            if isSessionStarted, let pauseStartTime {
                totalPauseDuration = CMTimeAdd(totalPauseDuration, CMTimeSubtract(requestedTime, pauseStartTime))
            }
            latestResumeTime = requestedTime
            pauseStartTime = nil
        }
    }

    func writeVideoSample(_ sampleBuffer: CMSampleBuffer) {
        let sendable = SendableCameraSampleBuffer(sampleBuffer)

        writingQueue.sync { [weak self] in
            autoreleasepool {
                guard let self,
                      let assetWriter = self.assetWriter,
                      let videoInput = self.videoInput else {
                    return
                }

                let sampleBuffer = sendable.sampleBuffer
                let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

                guard !self.isPaused else { return }
                if let latestResumeTime = self.latestResumeTime, time < latestResumeTime { return }

                if !self.isSessionStarted {
                    self.sessionStartTime = time
                    assetWriter.startSession(atSourceTime: .zero)
                    self.isSessionStarted = true
                }

                var adjusted = time
                if let sessionStartTime = self.sessionStartTime {
                    adjusted = CMTimeSubtract(adjusted, sessionStartTime)
                }
                if self.totalPauseDuration > .zero {
                    adjusted = CMTimeSubtract(adjusted, self.totalPauseDuration)
                }
                if let latestAppendedTime = self.latestAppendedTime, adjusted <= latestAppendedTime { return }
                guard adjusted >= .zero,
                      videoInput.isReadyForMoreMediaData,
                      assetWriter.status == .writing,
                      let retimed = Self.retime(sampleBuffer, to: adjusted) else {
                    return
                }
                if videoInput.append(retimed) {
                    self.latestAppendedTime = adjusted
                } else if assetWriter.status == .failed {
                    AppLog.event("recording", "camera_writer_append_failed", fields: [
                        "error": assetWriter.error.map(AppLog.error) ?? "unknown"
                    ])
                }
            }
        }
    }

    func finish() async -> CameraRecordingResult? {
        await withCheckedContinuation { continuation in
            writingQueue.async { [weak self] in
                guard let self, let assetWriter = self.assetWriter else {
                    continuation.resume(returning: nil)
                    return
                }

                let result: CameraRecordingResult? = self.sessionStartTime.map {
                    CameraRecordingResult(
                        firstFrameUptime: $0.seconds,
                        pixelWidth: self.pixelWidth,
                        pixelHeight: self.pixelHeight
                    )
                }

                let appendedFrame = self.latestAppendedTime != nil
                self.videoInput?.markAsFinished()
                assetWriter.finishWriting {
                    let succeeded = appendedFrame && assetWriter.status == .completed
                    if !succeeded, let outputURL = self.outputURL, FileManager.default.fileExists(atPath: outputURL.path) {
                        let destination = try? UpshotStorage.trashItem(at: outputURL)
                        AppLog.event("recording", "camera_recording_finish_failed", fields: [
                            "error": assetWriter.error.map(AppLog.error) ?? "unknown",
                            "outcome": destination == nil ? "trash_failed_kept_in_place" : "trashed",
                            "destination": destination.map { AppLog.path($0.path) } ?? "none"
                        ])
                    }
                    self.reset()
                    continuation.resume(returning: succeeded ? result : nil)
                }
            }
        }
    }

    func cancel() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writingQueue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }
                assetWriter?.cancelWriting()
                if let outputURL {
                    try? FileManager.default.removeItem(at: outputURL)
                }
                reset()
                continuation.resume()
            }
        }
    }

    private func reset() {
        assetWriter = nil
        videoInput = nil
        outputURL = nil
        isSessionStarted = false
        sessionStartTime = nil
        isPaused = false
        pauseStartTime = nil
        totalPauseDuration = .zero
        latestResumeTime = nil
        latestAppendedTime = nil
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
}

nonisolated private struct SendableCameraSampleBuffer: @unchecked Sendable {
    let sampleBuffer: CMSampleBuffer

    init(_ sampleBuffer: CMSampleBuffer) {
        self.sampleBuffer = sampleBuffer
    }
}
