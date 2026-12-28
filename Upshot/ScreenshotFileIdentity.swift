import Darwin
import Foundation

nonisolated struct ScreenshotFileIdentity: Codable, Sendable, Equatable {
    var device: Int32
    var inode: UInt64
    var size: Int64
    var modifiedSeconds: Int64
    var modifiedNanoseconds: Int64
    var changedSeconds: Int64
    var changedNanoseconds: Int64

    var modificationTime: TimeInterval {
        Double(modifiedSeconds) + Double(modifiedNanoseconds) / 1_000_000_000
    }

    func hasSameContentAttributes(as other: Self) -> Bool {
        device == other.device && inode == other.inode && size == other.size
            && modifiedSeconds == other.modifiedSeconds && modifiedNanoseconds == other.modifiedNanoseconds
    }

    func matchesSource(at url: URL, pixelFingerprint: String?) -> Bool {
        guard let current = Self.read(url), hasSameContentAttributes(as: current) else { return false }
        guard current != self, let pixelFingerprint else { return true }
        guard CaptureImageFingerprint.pixels(at: url) == pixelFingerprint,
              let after = Self.read(url), current.hasSameContentAttributes(as: after) else { return false }
        return after == current || CaptureImageFingerprint.pixels(at: url) == pixelFingerprint
    }

    static func read(_ url: URL) -> Self? {
        var value = stat()
        guard lstat(url.path, &value) == 0, value.st_mode & S_IFMT == S_IFREG else { return nil }
        return Self(device: value.st_dev, inode: value.st_ino, size: value.st_size,
                    modifiedSeconds: Int64(value.st_mtimespec.tv_sec), modifiedNanoseconds: Int64(value.st_mtimespec.tv_nsec),
                    changedSeconds: Int64(value.st_ctimespec.tv_sec), changedNanoseconds: Int64(value.st_ctimespec.tv_nsec))
    }
}

nonisolated struct CaptureDeferredAnalysis: Codable, Sendable, Equatable {
    var identity: ScreenshotFileIdentity
    var originalIndexSaveTime: Date
    var reason: String
    var historicalSearch: CaptureHistoricalSearch?
    var automaticRecognitionState: CaptureHistoricalSearch.State?
}

nonisolated struct CaptureHistoricalSearch: Codable, Sendable, Equatable {
    enum State: String, Codable, Sendable {
        case pending, running, failed, completed
    }
    var text: String
    var state: State
    var observedIdentity: ScreenshotFileIdentity?
    var indexedFields: [String: String]?
    var libraryFields: [String: String]?
    var pixelFingerprint: String?

    var fields: [String: String] { indexedFields ?? (text.isEmpty ? [:] : ["ocr_text": text]) }
    var fieldNames: [String] { fields.keys.sorted() }
    var libraryText: String { (libraryFields ?? ["ocr_text": text]).sorted { $0.key < $1.key }.map(\.value).joined(separator: "\n") }
    var provenance: String { state == .completed ? "unverified_fields" : state == .failed ? "unverified_failed" : "unverified_pending" }

    mutating func retire(_ names: Set<String>) {
        indexedFields = fields.filter { !names.contains($0.key) }
        libraryFields = (libraryFields ?? ["ocr_text": text]).filter { !names.contains($0.key) }
        text = indexedFields?["ocr_text"] ?? ""
    }
}

nonisolated struct CaptureHistoricalSearchCohort: Codable, Sendable {
    var identities: [String: ScreenshotFileIdentity]
}

nonisolated struct CaptureMetadataRepairProvenance: Codable, Sendable, Equatable {
    var originalFingerprint: String
    var originalIndexSaveTime: Date
    var writeEventTime: Date
    var inferredIdentity: ScreenshotFileIdentity
}
