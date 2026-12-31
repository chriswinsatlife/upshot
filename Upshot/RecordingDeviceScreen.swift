@preconcurrency import AVFoundation
import CoreMediaIO
import Foundation

// USB screen streams are muxed devices, distinct from Continuity webcams.
nonisolated final class RecordingDeviceScreen: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
    AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    static func devices() -> [AVCaptureDevice] {
        guard !UpshotStorage.isRenderingStates else { return [] }
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var enabled: UInt32 = 1
        let status = CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil,
                                               UInt32(MemoryLayout.size(ofValue: enabled)), &enabled)
        if status != noErr {
            AppLog.event("recording", "device_screen_discovery_failed", fields: ["status": String(status)])
        }
        return AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .muxed, position: .unspecified)
            .devices.filter { $0.isConnected && !$0.isSuspended }
    }

    private let queue = DispatchQueue(label: "co.chrisyork.upshot.device-screen")
    private let session = AVCaptureSession()
    private let video = AVCaptureVideoDataOutput()
    private let microphone = AVCaptureAudioDataOutput()
    private let deviceID: String
    private let microphoneID: String?
    private var observers: [NSObjectProtocol] = []
    private var size: CMVideoDimensions?
    private var terminalError: Error?
    private var destination: ScreenRecordingCapture?
    private var began: CMTime?
    private var firstWrittenTime: CMTime?

    init(deviceID: String, microphoneID: String?) {
        self.deviceID = deviceID
        self.microphoneID = microphoneID
    }

    func prepare() async throws -> CMVideoDimensions {
        try await queue.submit {
            guard let device = Self.devices().first(where: { $0.uniqueID == self.deviceID }) else {
                throw DeviceScreenError.unavailable
            }
            let input = try AVCaptureDeviceInput(device: device)
            guard self.session.canAddInput(input) else { throw DeviceScreenError.unavailable }
            self.session.addInputWithNoConnections(input)
            self.video.alwaysDiscardsLateVideoFrames = true
            self.video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            self.video.setSampleBufferDelegate(self, queue: self.queue)
            guard let port = input.ports.first(where: { $0.mediaType == .video || $0.mediaType == .muxed }),
                  self.session.canAddOutput(self.video) else { throw DeviceScreenError.unavailable }
            self.session.addOutputWithNoConnections(self.video)
            let connection = AVCaptureConnection(inputPorts: [port], output: self.video)
            guard self.session.canAddConnection(connection) else { throw DeviceScreenError.unavailable }
            self.session.addConnection(connection)
            if let id = self.microphoneID {
                guard let mic = RecordingDeviceCatalog.microphone(withID: id) else { throw DeviceScreenError.microphone }
                let audio = try AVCaptureDeviceInput(device: mic)
                guard self.session.canAddInput(audio) else { throw DeviceScreenError.microphone }
                self.session.addInputWithNoConnections(audio)
                self.microphone.setSampleBufferDelegate(self, queue: self.queue)
                guard let port = audio.ports.first(where: { $0.mediaType == .audio }),
                      self.session.canAddOutput(self.microphone) else { throw DeviceScreenError.microphone }
                self.session.addOutputWithNoConnections(self.microphone)
                let connection = AVCaptureConnection(inputPorts: [port], output: self.microphone)
                guard self.session.canAddConnection(connection) else { throw DeviceScreenError.microphone }
                self.session.addConnection(connection)
            }
            for (notification, object) in [(AVCaptureDevice.wasDisconnectedNotification, device as NSObject),
                                            (AVCaptureSession.runtimeErrorNotification, self.session as NSObject),
                                            (AVCaptureSession.wasInterruptedNotification, self.session as NSObject)] {
                self.observers.append(NotificationCenter.default.addObserver(forName: notification, object: object, queue: nil) { [weak self] _ in
                    guard let self else { return }
                    self.queue.async { self.fail(.disconnected) }
                })
            }
            self.session.startRunning()
            guard self.session.isRunning else { throw DeviceScreenError.unavailable }
        }
        for _ in 0..<100 {
            try Task.checkCancellation()
            if let size = try await queue.submit({
                if let error = self.terminalError { throw error }
                return self.size
            }) { return size }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw DeviceScreenError.unavailable
    }

    // Discovery and countdown frames only establish dimensions. Start the timer
    // after a fresh device frame has actually reached the movie.
    func begin(_ destination: ScreenRecordingCapture) async throws -> CMTime {
        try Task.checkCancellation()
        try await queue.submit {
            if let error = self.terminalError { throw error }
            self.destination = destination
            self.began = CMClockGetTime(CMClockGetHostTimeClock())
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let time = try await queue.submit({
                if let error = self.terminalError { throw error }
                return self.firstWrittenTime
            }) {
                try Task.checkCancellation()
                return time
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw DeviceScreenError.noFrames
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.destination = nil
                self.observers.forEach { NotificationCenter.default.removeObserver($0) }
                self.observers.removeAll()
                self.video.setSampleBufferDelegate(nil, queue: nil)
                self.microphone.setSampleBufferDelegate(nil, queue: nil)
                if self.session.isRunning { self.session.stopRunning() }
                continuation.resume()
            }
        }
    }

    private func fail(_ error: DeviceScreenError) {
        guard terminalError == nil else { return }
        terminalError = error
        // During startup begin() propagates the error through finishFailedStart.
        if firstWrittenTime != nil { destination?.onError?(error) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard terminalError == nil, sample.isValid, sample.dataReadiness == .ready else { return }
        if output === video {
            guard let pixel = sample.imageBuffer else { return }
            let dimensions = CMVideoDimensions(width: Int32(CVPixelBufferGetWidth(pixel)), height: Int32(CVPixelBufferGetHeight(pixel)))
            guard dimensions.width > 0, dimensions.height > 0 else { return }
            if let size, size.width != dimensions.width || size.height != dimensions.height {
                fail(.rotated)
                return
            }
            size = dimensions
        }
        guard let began, let destination else { return }
        guard let clock = session.synchronizationClock else { fail(.missingClock); return }
        let time = CMSyncConvertTime(sample.presentationTimeStamp, from: clock, to: CMClockGetHostTimeClock())
        guard time.isNumeric else { fail(.missingClock); return }
        guard time >= began else { return }
        var timing = CMSampleTimingInfo()
        guard CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &timing) == noErr else { fail(.missingClock); return }
        timing.presentationTimeStamp = time
        timing.decodeTimeStamp = .invalid
        var aligned: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample,
                    sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &aligned) == noErr,
              let aligned else { fail(.unavailable); return }
        if output === video {
            let accepted = destination.onVideoFrame?(aligned) == true
            if accepted && firstWrittenTime == nil { firstWrittenTime = time }
        } else if output === microphone, let firstWrittenTime, time >= firstWrittenTime {
            destination.onAudioSample?(aligned, .microphone)
        }
    }
}

private extension DispatchQueue {
    nonisolated func submit<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            async { continuation.resume(with: Result { try body() }) }
        }
    }
}

nonisolated enum DeviceScreenError: LocalizedError {
    case unavailable, microphone, disconnected, rotated, missingClock, noFrames
    var errorDescription: String? {
        switch self {
        case .missingClock: "Could not synchronize the device video. Reconnect the device and try again."
        case .noFrames: "No new video frames arrived from the device. Unlock it and try again."
        case .unavailable: "Connect the iPhone or iPad by USB, unlock it, trust this Mac, then choose the device again."
        case .microphone: "The selected microphone could not start. Choose another microphone or turn it off."
        case .disconnected: "The device stopped sending video. Check the cable and unlock the device."
        case .rotated: "The device screen size changed. Keep the device in one orientation while recording."
        }
    }
}
