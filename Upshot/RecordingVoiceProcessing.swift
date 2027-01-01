import Foundation

nonisolated struct RecordingVoiceSettings: Codable, Equatable, Sendable {
    var reduceNoise = false
    var levelVoice = false
    var enabled: Bool { reduceNoise || levelVoice }
}

/// ScreenRecordingWriter adds system audio first, then the mono microphone.
/// If a source failed, do not guess which of the surviving tracks is speech.
nonisolated struct RecordingMicrophoneProcessing: Sendable {
    let settings: RecordingVoiceSettings
    let index: Int

    init?(settings: RecordingVoiceSettings?, manifest: CaptureManifest?) {
        guard let settings, settings.enabled, let manifest, manifest.includesMicrophone else { return nil }
        self.settings = settings
        index = manifest.includesSystemAudio ? 1 : 0
    }

    private init(singleTrack settings: RecordingVoiceSettings) {
        self.settings = settings
        index = 0
    }

    func isolatedTrack(_ track: Int, count: Int) -> Self? {
        settings(for: track, count: count).map(Self.init(singleTrack:))
    }

    func settings(for track: Int, count: Int) -> RecordingVoiceSettings? {
        count == index + 1 && track == index ? settings : nil
    }
}

/// Causal dynamics, one instance per channel. No look-ahead, buffering or
/// allocation inside process(), so cuts and camera timing stay unchanged.
nonisolated struct RecordingVoiceProcessor {
    private let settings: RecordingVoiceSettings
    private let highPass: Double
    private let powerRate: Double
    private let gateAttack: Double
    private let gateRelease: Double
    private let peakDecay: Double
    private let levelAttack: Double
    private let levelRelease: Double

    private var previous = 0.0
    private var filtered = 0.0
    private var power = 0.0
    private var gate = 0.1
    private var peak = 0.0
    private var level = 1.0

    init(settings: RecordingVoiceSettings, sampleRate: Double) {
        self.settings = settings
        let rate = max(1, sampleRate)
        func coefficient(_ seconds: Double) -> Double { 1 - exp(-1 / (rate * seconds)) }
        highPass = exp(-2 * .pi * 85 / rate)
        powerRate = coefficient(0.006)
        gateAttack = coefficient(0.001)
        gateRelease = coefficient(0.075)
        peakDecay = 1 - coefficient(0.35)
        levelAttack = coefficient(0.006)
        levelRelease = coefficient(0.16)
    }

    mutating func reset() {
        previous = 0
        filtered = 0
        power = 0
        gate = 0.1
        peak = 0
        level = 1
    }

    mutating func process(_ input: Double) -> Double {
        var sample = input.isFinite ? input : 0
        if settings.reduceNoise {
            // Roll off low-frequency rumble, then smoothly attenuate background
            // sound in gaps. A soft transition avoids chopping the ends of words.
            filtered = highPass * (filtered + sample - previous)
            previous = sample
            power += (filtered * filtered - power) * powerRate
            let openness = min(1, max(0, (power.squareRoot() - 0.004) / 0.010))
            let target = 0.1 + 0.9 * openness * openness * (3 - 2 * openness)
            gate += (target - gate) * (target > gate ? gateAttack : gateRelease)
            sample = filtered * gate
        }
        if settings.levelVoice {
            // Follow speech peaks. Limit makeup gain to 12 dB and release to
            // unity in pauses instead of bringing room noise up to speech level.
            peak = max(abs(sample), peak * peakDecay)
            let target = peak < 0.025 ? 1 : min(4, 0.38 / peak)
            level += (target - level) * (target < level ? levelAttack : levelRelease)
            sample *= level
            let over = abs(sample) - 0.8
            if over > 0 {
                sample = (sample < 0 ? -1 : 1) * (0.8 + over / (1 + 5 * over))
            }
        }
        return sample
    }
}
