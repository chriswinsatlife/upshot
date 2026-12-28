import AVFoundation
import Foundation

nonisolated extension VideoCompressionSettings {
    static let longestEdgeSupportedByH264HardwareEncoder: CGFloat = 4096

    var playsInBrowsers: Bool {
        codec == .h264 && effectiveContainer == .mp4
    }

    func playableInBrowsers(sourceSize: CGSize) throws -> VideoCompressionSettings {
        var settings = self
        settings.codec = .h264
        settings.container = .mp4
        let outputSize = try RecordingStudioExporter.outputSize(source: sourceSize, settings: settings)
        if max(outputSize.width, outputSize.height) > Self.longestEdgeSupportedByH264HardwareEncoder {
            settings.resolution = .p2160
        }
        return settings
    }
}

nonisolated enum BrowserPlayableVideoFile {
    enum ConversionError: LocalizedError {
        case unsupported

        var errorDescription: String? {
            "This video could not be converted to a format that web browsers play."
        }
    }

    static func temporaryConversion(of sourceURL: URL) async throws -> URL? {
        let asset = AVURLAsset(url: sourceURL)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let format = try? await track.load(.formatDescriptions).first else { return nil }
        let isH264 = format.mediaSubType == .h264
        if isH264, ["mp4", "m4v"].contains(sourceURL.pathExtension.lowercased()) { return nil }

        let destinationURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("upshot-shared-video-\(UUID().uuidString)")
            .appendingPathExtension(VideoExportContainer.mp4.fileExtension)
        let started = Date()
        do {
            if isH264 {
                try await VideoContainerRemuxer.remux(from: sourceURL, to: destinationURL, as: .mp4)
            } else {
                try await encodeH264(asset, size: track.load(.naturalSize), to: destinationURL)
            }
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
        AppLog.event("recording", "cloud_upload_video_converted", fields: [
            "method": isH264 ? "container" : "encode",
            "seconds": String(Date().timeIntervalSince(started))
        ])
        return destinationURL
    }

    private static func encodeH264(_ asset: AVURLAsset, size: CGSize, to destinationURL: URL) async throws {
        let exceedsEncoderLimit = max(abs(size.width), abs(size.height))
            > VideoCompressionSettings.longestEdgeSupportedByH264HardwareEncoder
        let preset = exceedsEncoderLimit ? AVAssetExportPreset3840x2160 : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: asset, presetName: preset),
              session.supportedFileTypes.contains(.mp4) else {
            throw ConversionError.unsupported
        }
        session.shouldOptimizeForNetworkUse = true
        try await session.export(to: destinationURL, as: .mp4)
    }
}
