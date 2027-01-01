import AVFoundation
import AudioToolbox
import MediaToolbox

/// Shared by player items and both export paths. A processing tap supports
/// amplification above unity, unlike AVAudioMix's 0...1 volume parameter.
nonisolated enum RecordingAudioGain {
    static func normalized(_ volume: Double) -> Double {
        volume.isFinite ? min(2, max(0, volume)) : 1
    }

    static func makeMix(
        tracks: [AVAssetTrack],
        volume: Double,
        clipTimeline: RecordingClipTimeline? = nil,
        microphone: RecordingMicrophoneProcessing? = nil
    ) -> AVAudioMix? {
        let parameters = inputParameters(tracks: tracks, volume: volume, clipTimeline: clipTimeline, microphone: microphone)
        guard !parameters.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = parameters
        return mix
    }

    static func inputParameters(
        tracks: [AVAssetTrack],
        volume: Double,
        clipTimeline: RecordingClipTimeline? = nil,
        microphone: RecordingMicrophoneProcessing? = nil
    ) -> [AVMutableAudioMixInputParameters] {
        let gain = Float(normalized(volume))
        let mutedRanges = clipTimeline.map { RecordingCompositionBuilder.recordedAudioMuteRanges(in: $0) } ?? []
        guard gain != 1 || !mutedRanges.isEmpty || microphone != nil else { return [] }
        return tracks.enumerated().map { index, track in
            let voice = microphone?.settings(for: index, count: tracks.count)
            let parameters = AVMutableAudioMixInputParameters(track: track)
            let mixVolume = min(gain, 1)
            if gain > 1 || voice != nil || !mutedRanges.isEmpty {
                parameters.audioTapProcessor = makeTap(gain: max(1, gain), voice: voice, mutedRanges: mutedRanges)
            }
            // Volume automation interpolates across cuts in AVAssetReader.
            // Silence the track if a required mute tap could not be created.
            let missingMuteTap = !mutedRanges.isEmpty && parameters.audioTapProcessor == nil
            parameters.setVolume(missingMuteTap ? 0 : mixVolume, at: .zero)
            return parameters
        }
    }

    private final class State {
        let gain: Float
        var format = AudioStreamBasicDescription()
        let voice: RecordingVoiceSettings?
        var channels: [RecordingVoiceProcessor] = []

        let mutedRanges: [CMTimeRange]

        init(gain: Float, voice: RecordingVoiceSettings?, mutedRanges: [CMTimeRange]) {
            self.mutedRanges = mutedRanges
            self.gain = gain
            self.voice = voice
        }

        func prepare(_ format: AudioStreamBasicDescription) {
            self.format = format
            if let voice {
                channels = Array(
                    repeating: RecordingVoiceProcessor(settings: voice, sampleRate: format.mSampleRate),
                    count: Int(format.mChannelsPerFrame)
                )
            }
        }

        func silenceMutedFrames(in buffers: UnsafeMutablePointer<AudioBufferList>, time: CMTimeRange, frames: Int) {
            guard !mutedRanges.isEmpty, frames > 0 else { return }
            guard time.start.isNumeric, time.duration.isNumeric, time.duration > .zero else {
                // Without a timestamp, no part of this buffer is known to be audible.
                for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                    if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
                }
                return
            }
            let end = CMTimeRangeGetEnd(time)
            // Mute ranges are sorted and non-overlapping. Seek directly to the
            // first candidate, including after scrubbing or a speed change.
            var lo = 0, hi = mutedRanges.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if CMTimeRangeGetEnd(mutedRanges[mid]) <= time.start { lo = mid + 1 }
                else { hi = mid }
            }
            guard lo < mutedRanges.count, mutedRanges[lo].start < end else { return }
            let bytesPerFrame = Int(format.mBytesPerFrame)
            let scale = Double(frames) / time.duration.seconds
            guard scale.isFinite else { return }
            while lo < mutedRanges.count, mutedRanges[lo].start < end {
                let range = CMTimeRangeGetIntersection(time, otherRange: mutedRanges[lo])
                let startFrame = max(0, Int(((range.start - time.start).seconds * scale).rounded(.down)))
                let endFrame = min(frames, Int(((CMTimeRangeGetEnd(range) - time.start).seconds * scale).rounded(.up)))
                let startByte = startFrame * bytesPerFrame
                for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                    guard let data = buffer.mData else { continue }
                    let endByte = min(Int(buffer.mDataByteSize), endFrame * bytesPerFrame)
                    if endByte > startByte { memset(data.advanced(by: startByte), 0, endByte - startByte) }
                }
                lo += 1
            }
        }

        func process(_ value: Double, channel: Int) -> Double {
            let clean = channels.indices.contains(channel) ? channels[channel].process(value) : value
            return min(1, max(-1, clean * Double(gain)))
        }
    }

    private static func makeTap(gain: Float, voice: RecordingVoiceSettings?, mutedRanges: [CMTimeRange]) -> MTAudioProcessingTap? {
        let storage = Unmanaged.passRetained(State(gain: gain, voice: voice, mutedRanges: mutedRanges)).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: storage,
            init: { _, clientInfo, tapStorage in tapStorage.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                let state = Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                state.prepare(format.pointee)
            },
            unprepare: nil,
            process: { tap, frames, flags, buffers, framesOut, flagsOut in
                var time = CMTimeRange.invalid
                let status = MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, &time, framesOut)
                guard status == noErr else { framesOut.pointee = 0; return }
                let state = Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                state.silenceMutedFrames(in: buffers, time: time, frames: framesOut.pointee)
                guard state.gain != 1 || state.voice != nil else { return }
                // Clear any high-pass filter tail inside muted intervals too.
                defer {
                    if state.voice?.reduceNoise == true {
                        state.silenceMutedFrames(in: buffers, time: time, frames: framesOut.pointee)
                    }
                }
                let format = state.format
                if flags & kMTAudioProcessingTapFlag_StartOfStream != 0 {
                    for i in state.channels.indices { state.channels[i].reset() }
                }
                var channelOffset = 0
                for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                    let count = max(1, Int(buffer.mNumberChannels))
                    defer { channelOffset += count }
                    guard let data = buffer.mData else { continue }
                    let bytes = min(Int(buffer.mDataByteSize), framesOut.pointee * Int(format.mBytesPerFrame))
                    if format.mFormatFlags & kAudioFormatFlagIsFloat != 0 {
                        if format.mBitsPerChannel == 32 {
                            let samples = data.assumingMemoryBound(to: Float.self)
                            for i in 0..<(bytes / 4) {
                                samples[i] = Float(state.process(Double(samples[i]), channel: channelOffset + i % count))
                            }
                        } else if format.mBitsPerChannel == 64 {
                            let samples = data.assumingMemoryBound(to: Double.self)
                            for i in 0..<(bytes / 8) {
                                samples[i] = state.process(samples[i], channel: channelOffset + i % count)
                            }
                        }
                    } else if format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0 {
                        if format.mBitsPerChannel == 16 {
                            let samples = data.assumingMemoryBound(to: Int16.self)
                            for i in 0..<(bytes / 2) {
                                let scale = -Double(Int16.min)
                                let value = state.process(Double(samples[i]) / scale, channel: channelOffset + i % count)
                                samples[i] = Int16(min(Double(Int16.max), value * scale))
                            }
                        } else if format.mBitsPerChannel == 32 {
                            let samples = data.assumingMemoryBound(to: Int32.self)
                            for i in 0..<(bytes / 4) {
                                let scale = -Double(Int32.min)
                                let value = state.process(Double(samples[i]) / scale, channel: channelOffset + i % count)
                                samples[i] = Int32(min(Double(Int32.max), value * scale))
                            }
                        }
                    }
                }
            }
        )
        var tap: MTAudioProcessingTap?
        // The leveler must not compensate for the volume slider.
        let placement = voice == nil ? kMTAudioProcessingTapCreationFlag_PostEffects : kMTAudioProcessingTapCreationFlag_PreEffects
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, placement, &tap)
        guard status == noErr else {
            Unmanaged<State>.fromOpaque(storage).release()
            return nil
        }
        return tap
    }
}
