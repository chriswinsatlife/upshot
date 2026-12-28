import Foundation
import ImageIO

nonisolated struct CaptureAnalysisRepair {
    struct HistoryEntry: Decodable, Sendable {
        var id: String
        var fileName: String
        var pixelWidth: Int
        var pixelHeight: Int
        var hasEdits: Bool?
        var source: CaptureSource?
    }

    struct WriteEvent: Sendable {
        var time: Date
        var name: String
        var fields: [String: String]
    }

    private struct HistoryRecord: Decodable {
        var entry: HistoryEntry?
        init(from decoder: Decoder) throws { entry = try? HistoryEntry(from: decoder) }
    }

    enum Resolution {
        case valid(CaptureAnalysis)
        case inferred(CaptureAnalysis)
        case deferred(CaptureAnalysis)
        case needsRecognition(reason: String)
    }

    var history: [String: HistoryEntry]
    var historyDirectory: URL
    var events: [String: [WriteEvent]]

    init(historyURL: URL, historyDirectory: URL, logsDirectory: URL) {
        self.historyDirectory = historyDirectory
        let records = (try? JSONDecoder().decode([HistoryRecord].self, from: Data(contentsOf: historyURL))) ?? []
        let rows = records.compactMap(\.entry)
        history = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        events = Self.readEvents(in: logsDirectory)
    }

    func resolve(_ analysis: CaptureAnalysis, savedAt: Date) -> Resolution {
        guard let separator = analysis.fingerprint.lastIndex(of: ":"),
              let originalTime = TimeInterval(analysis.fingerprint[analysis.fingerprint.index(after: separator)...]) else {
            return .needsRecognition(reason: "malformed_fingerprint")
        }
        let originalPath = String(analysis.fingerprint[..<separator])
        if let historical = analysis.historicalSearch {
            guard let row = history[analysis.id], row.hasEdits != true,
                  historyDirectory.appendingPathComponent(row.fileName).standardizedFileURL == URL(fileURLWithPath: originalPath).standardizedFileURL,
                  historical.observedIdentity?.matchesSource(at: URL(fileURLWithPath: originalPath), pixelFingerprint: analysis.pixelFingerprint) == true else { return .needsRecognition(reason: "historical_identity_or_ownership_invalid") }
        }
        let imageURL = URL(fileURLWithPath: originalPath)
        guard let identity = ScreenshotFileIdentity.read(imageURL),
              let fingerprint = ScreenshotMetadataWriter.fingerprint(at: imageURL) else { return .needsRecognition(reason: "unreadable_or_missing_source") }
        if let deferred = analysis.deferredAnalysis {
            if deferred.historicalSearch != nil {
                guard let row = history[analysis.id], row.hasEdits != true,
                      historyDirectory.appendingPathComponent(row.fileName).standardizedFileURL == imageURL.standardizedFileURL else {
                    return .needsRecognition(reason: "deferred_ownership_invalid")
                }
            }
            guard deferred.identity.matchesSource(at: imageURL, pixelFingerprint: analysis.pixelFingerprint) else {
                return .needsRecognition(reason: "deferred_source_identity_changed")
            }
            var updated = analysis
            updated.deferredAnalysis?.identity = identity
            updated.deferredAnalysis?.historicalSearch?.observedIdentity = identity
            return .deferred(updated)
        }
        if let expected = analysis.sourceIdentity ?? analysis.metadataRepair?.inferredIdentity, expected != identity {
            let unchanged: Bool
            if expected.hasSameContentAttributes(as: identity) {
                unchanged = expected.matchesSource(at: imageURL, pixelFingerprint: analysis.pixelFingerprint)
            } else {
                unchanged = analysis.pixelFingerprint.map { CaptureImageFingerprint.pixels(at: imageURL) == $0 } == true
                    && ScreenshotFileIdentity.read(imageURL) == identity
            }
            guard unchanged else { return .needsRecognition(reason: "source_identity_or_pixels_changed") }
            var updated = analysis
            updated.sourceIdentity = identity
            updated.fingerprint = fingerprint
            return .inferred(updated)
        }
        if analysis.fingerprint == fingerprint { return .valid(analysis) }
        guard ["png", "jpg", "jpeg", "heic", "tiff", "tif"].contains(imageURL.pathExtension.lowercased()) else {
            return .valid(analysis)
        }
        guard analysis.version == CaptureAnalysis.currentVersion,
              analysis.textRecognitionNeedsRetry != true,
              analysis.textRecognitionNeedsRetry != nil || !analysis.lines.isEmpty else { return .valid(analysis) }
        guard let row = history[analysis.id] else {
            return deferAnalysis(analysis, identity: identity, savedAt: savedAt, reason: "missing_history_provenance")
        }
        let expectedURL = historyDirectory.appendingPathComponent(row.fileName)
        guard imageURL.standardizedFileURL == expectedURL.standardizedFileURL else { return .needsRecognition(reason: "history_path_changed") }
        guard row.hasEdits != true else { return .needsRecognition(reason: "edit_flag_with_unknown_timing") }
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return deferAnalysis(analysis, identity: identity, savedAt: savedAt, reason: "unreadable_image_metadata")
        }
        guard width == row.pixelWidth, height == row.pixelHeight else { return .needsRecognition(reason: "dimensions_changed") }
        let candidates = events[row.fileName] ?? []
        let currentMilliseconds = (identity.modificationTime * 1000).rounded()
        let matching = candidates.filter { event in
            let elapsed = (event.time.timeIntervalSince1970 * 1000).rounded() - currentMilliseconds
            return elapsed >= 0 && elapsed <= 1000 && event.name == "screenshot_file_metadata_written"
        }
        if matching.isEmpty, let latest = candidates.filter({ $0.name == "screenshot_file_metadata_written" }).max(by: { $0.time < $1.time }),
           identity.modificationTime > latest.time.timeIntervalSince1970 + 0.001 {
            return .needsRecognition(reason: "modification_after_metadata_write")
        }
        guard identity.modificationTime > originalTime,
              savedAt.timeIntervalSince1970 >= originalTime,
              savedAt.timeIntervalSince1970 <= identity.modificationTime,
              matching.count == 1, let event = matching.first else {
            return deferAnalysis(analysis, identity: identity, savedAt: savedAt, reason: "missing_or_ambiguous_write_provenance")
        }
        let expectedMethod = imageURL.pathExtension.lowercased() == "png" ? "png_lossless_reencode" : "lossless_copy"
        let expectedOCR = analysis.text.isEmpty ? "false" : "true"
        guard event.fields["capture_id"] == analysis.id,
              event.fields["method"] == expectedMethod,
              event.fields["xmp_capture_id_verified"] == "true",
              event.fields["has_ocr"] == expectedOCR,
              !candidates.contains(where: { $0.time >= savedAt && $0.name != "screenshot_file_metadata_written" }),
              !candidates.contains(where: { $0.time > event.time && $0.fields["capture_id"] == analysis.id }) else {
            return deferAnalysis(analysis, identity: identity, savedAt: savedAt, reason: "conflicting_write_provenance")
        }
        let payload = CaptureFileMetadataPayload(captureID: analysis.id, title: analysis.title,
            ocrText: analysis.text, category: analysis.category?.rawValue, keywords: analysis.keywords, source: row.source)
        guard ScreenshotMetadataWriter.matchesStoredAnalysis(payload, at: imageURL),
              ScreenshotFileIdentity.read(imageURL) == identity else {
            return deferAnalysis(analysis, identity: identity, savedAt: savedAt, reason: "metadata_or_file_identity_mismatch")
        }
        var repaired = analysis
        repaired.metadataRepair = CaptureMetadataRepairProvenance(originalFingerprint: analysis.fingerprint,
            originalIndexSaveTime: savedAt, writeEventTime: event.time, inferredIdentity: identity)
        repaired.sourceIdentity = identity
        repaired.pixelFingerprint = CaptureImageFingerprint.pixels(at: imageURL)
        repaired.fingerprint = fingerprint
        return .inferred(repaired)
    }


    private func deferAnalysis(_ analysis: CaptureAnalysis, identity: ScreenshotFileIdentity, savedAt: Date, reason: String) -> Resolution {
        var deferred = analysis
        deferred.deferredAnalysis = CaptureDeferredAnalysis(identity: identity, originalIndexSaveTime: savedAt, reason: reason)
        return .deferred(deferred)
    }

    private static func readEvents(in directory: URL) -> [String: [WriteEvent]] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fieldPattern = #/(?:^| )([a-z_]+)="((?:\\.|[^"\\])*)"/#
        var records: [String: [WriteEvent]] = [:]
        for file in files where file.lastPathComponent == "upshot.log" || file.lastPathComponent.hasPrefix("upshot.log.") {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                guard line.contains("event=screenshot_file_metadata_written") || line.contains("event=screenshot_xmp_") else { continue }
                guard let firstSpace = line.firstIndex(of: " "), let time = formatter.date(from: String(line[..<firstSpace])),
                      let eventRange = line.range(of: "event="),
                      let eventEnd = line[eventRange.upperBound...].firstIndex(of: " ") else { continue }
                let name = String(line[eventRange.upperBound..<eventEnd])
                var fields: [String: String] = [:]
                for match in line.matches(of: fieldPattern) {
                    let encoded = "\"\(match.2)\""
                    if let data = encoded.data(using: .utf8), let value = try? JSONDecoder().decode(String.self, from: data) {
                        fields[String(match.1)] = value
                    }
                }
                guard let filename = fields["file"] else { continue }
                records[filename, default: []].append(WriteEvent(time: time, name: name, fields: fields))
            }
        }
        return records
    }
}
