import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct CaptureFileMetadataPayload: Sendable {
    var captureID: String?
    var title: String?
    var ocrText: String?
    var category: String?
    var keywords: [String] = []
    var source: CaptureSource?
    var expectedFingerprint: String?
    var expectedIdentity: ScreenshotFileIdentity?
}

nonisolated enum ScreenshotMetadataWriter {
    static let upshotNamespace = "https://upshot.chrisyork.co/ns/1.0/"
    static let upshotPrefix = "upshot"
    static let whereFromsAttr = "com.apple.metadata:kMDItemWhereFroms"
    static let keywordsAttr = "com.apple.metadata:kMDItemKeywords"

    private enum XMPWriteResult {
        case written(method: String)
        case unsupported(type: String, reason: String)
        case failed
    }

    @discardableResult
    static func write(_ payload: CaptureFileMetadataPayload, to url: URL) -> ScreenshotFileIdentity? {
        ScreenshotEditFileTransaction.withImageAccess {
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            if let expected = payload.expectedIdentity, ScreenshotFileIdentity.read(url) != expected { return nil }
            if let expected = payload.expectedFingerprint, fingerprint(at: url) != expected {
                AppLog.event("library", "screenshot_xmp_write_skipped", fields: [
                    "file": url.lastPathComponent, "reason": "image_changed_since_analysis"
                ])
                return nil
            }
            let method: String
            switch writeXMP(payload, to: url) {
            case .written(let writtenMethod):
                method = writtenMethod
                _ = writeSpotlightAttributes(payload, to: url)
            case .unsupported(let type, let reason):
                let wroteSpotlight = writeSpotlightAttributes(payload, to: url)
                AppLog.event("library", "screenshot_xmp_write_skipped", fields: [
                    "file": url.lastPathComponent,
                    "type": type,
                    "reason": reason,
                    "capture_id": payload.captureID ?? "",
                    "spotlight_written": String(wroteSpotlight),
                ])
                return ScreenshotFileIdentity.read(url)
            case .failed:
                return nil
            }
            let readBack = readCaptureIdentifier(at: url)
            AppLog.event("library", "screenshot_file_metadata_written", fields: [
                "file": url.lastPathComponent,
                "method": method,
                "capture_id": payload.captureID ?? "",
                "xmp_capture_id_verified": String(readBack != nil && readBack == payload.captureID),
                "has_url": String(payload.source?.url != nil),
                "has_repo": String(payload.source?.repoName != nil),
                "has_ocr": String(payload.ocrText?.isEmpty == false),
            ])
            return ScreenshotFileIdentity.read(url)
        }
    }

    private static func readCaptureIdentifier(at url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) else {
            return nil
        }
        return CGImageMetadataCopyStringValueWithPath(metadata, nil, "\(upshotPrefix):captureId" as CFString) as String?
    }

    static func stripPrivateMetadataCopy(of sourceURL: URL) -> URL? {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let type = CGImageSourceGetType(source) else {
            return nil
        }
        let ext = sourceURL.pathExtension.isEmpty ? "png" : sourceURL.pathExtension
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("upshot-upload-\(UUID().uuidString)")
            .appendingPathExtension(ext)
        let frameCount = CGImageSourceGetCount(source)
        guard let destination = CGImageDestinationCreateWithURL(tempURL as CFURL, type, max(frameCount, 1), nil) else {
            return nil
        }
        let contentType = UTType(type as String)
        let method: String
        let encoded: Bool
        if frameCount > 1 {
            method = "animated_frames_reencode"
            encoded = encodeAnimatedFramesWithoutMetadata(from: source, frameCount: frameCount, to: destination)
        } else if contentType?.conforms(to: .jpeg) == true {
            method = "jpeg_lossless_copy"
            let options: [CFString: Any] = [
                kCGImageDestinationMetadata: CGImageMetadataCreateMutable(),
                kCGImageDestinationMergeMetadata: false,
                kCGImageMetadataShouldExcludeXMP: true,
            ]
            encoded = CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil)
        } else if let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            let isPNG = contentType?.conforms(to: .png) == true
            method = isPNG ? "png_lossless_reencode" : "reencode_maximum_quality"
            let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
            var properties: [CFString: Any] = [:]
            for key in [kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight, kCGImagePropertyOrientation] {
                if let value = sourceProperties[key] { properties[key] = value }
            }
            if !isPNG {
                properties[kCGImageDestinationLossyCompressionQuality] = 1.0
            }
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            encoded = CGImageDestinationFinalize(destination)
        } else {
            method = "image_decode_failed"
            encoded = false
        }
        _ = removexattr(tempURL.path, whereFromsAttr, 0)
        _ = removexattr(tempURL.path, keywordsAttr, 0)
        let verified = encoded && !containsUpshotMetadata(at: tempURL)
        AppLog.event("library", "screenshot_upload_metadata_stripped", fields: [
            "file": sourceURL.lastPathComponent,
            "method": method,
            "encoded": String(encoded),
            "verified_clean": String(verified),
        ])
        guard verified else {
            try? FileManager.default.removeItem(at: tempURL)
            return nil
        }
        return tempURL
    }

    private static func encodeAnimatedFramesWithoutMetadata(from source: CGImageSource, frameCount: Int, to destination: CGImageDestination) -> Bool {
        let timingKeys = [kCGImagePropertyGIFDictionary, kCGImagePropertyPNGDictionary, kCGImagePropertyHEICSDictionary]
        if let containerProperties = CGImageSourceCopyProperties(source, nil) as? [CFString: Any] {
            let kept = containerProperties.filter { timingKeys.contains($0.key) }
            CGImageDestinationSetProperties(destination, kept as CFDictionary)
        }
        for index in 0..<frameCount {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return false }
            let frameProperties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
            let kept = frameProperties.filter { timingKeys.contains($0.key) }
            CGImageDestinationAddImage(destination, image, kept as CFDictionary)
        }
        return CGImageDestinationFinalize(destination)
    }

    private static func containsUpshotMetadata(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return true }
        if data.range(of: Data(upshotNamespace.utf8)) != nil {
            return true
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return true }
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) else { return false }
        let privatePaths = ["dc:title", "dc:description", "dc:subject", "\(upshotPrefix):captureId", "tiff:ImageDescription"]
        return privatePaths.contains { CGImageMetadataCopyTagWithPath(metadata, nil, $0 as CFString) != nil }
    }

    static func read(at url: URL) -> JSONValue {
        var xmp: [String: JSONValue] = [:]
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
            let stringPaths: [(String, String)] = [
                ("creatorTool", "xmp:CreatorTool"),
                ("title", "dc:title"),
                ("description", "dc:description"),
                ("captureId", "\(upshotPrefix):captureId"),
                ("appName", "\(upshotPrefix):appName"),
                ("bundleIdentifier", "\(upshotPrefix):bundleIdentifier"),
                ("windowTitle", "\(upshotPrefix):windowTitle"),
                ("url", "\(upshotPrefix):url"),
                ("domain", "\(upshotPrefix):domain"),
                ("documentPath", "\(upshotPrefix):documentPath"),
                ("repoName", "\(upshotPrefix):repoName"),
                ("repoRoot", "\(upshotPrefix):repoRoot"),
                ("gitBranch", "\(upshotPrefix):gitBranch"),
                ("category", "\(upshotPrefix):category"),
            ]
            for (key, path) in stringPaths {
                if let value = CGImageMetadataCopyStringValueWithPath(metadata, nil, path as CFString) as String?,
                   !value.isEmpty {
                    xmp[key] = .string(value)
                }
            }
            if let subjectTag = CGImageMetadataCopyTagWithPath(metadata, nil, "dc:subject" as CFString),
               let rawValue = CGImageMetadataTagCopyValue(subjectTag) {
                let values: [String]
                if let tags = rawValue as? [CGImageMetadataTag] {
                    values = tags.compactMap { CGImageMetadataTagCopyValue($0) as? String }.filter { !$0.isEmpty }
                } else if let strings = rawValue as? [String] {
                    values = strings.filter { !$0.isEmpty }
                } else {
                    values = []
                }
                if !values.isEmpty {
                    xmp["subjects"] = .array(values.map { .string($0) })
                }
            }
        }

        var spotlight: [String: JSONValue] = [:]
        if let whereFroms = readStringArrayXattr(whereFromsAttr, at: url), !whereFroms.isEmpty {
            spotlight["whereFroms"] = .array(whereFroms.map { .string($0) })
        }
        if let keywords = readStringArrayXattr(keywordsAttr, at: url), !keywords.isEmpty {
            spotlight["keywords"] = .array(keywords.map { .string($0) })
        }

        return [
            "path": .string(url.path),
            "xmp": .object(xmp),
            "spotlight": .object(spotlight),
        ]
    }

    static func fingerprint(at url: URL) -> String? {
        guard let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
        return "\(url.path):\(modified.timeIntervalSince1970)"
    }

    static func matchesStoredAnalysis(_ payload: CaptureFileMetadataPayload, at url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
              let identifier = payload.captureID else { return false }
        func value(_ path: String) -> String {
            CGImageMetadataCopyStringValueWithPath(metadata, nil, path as CFString) as String? ?? ""
        }
        let expectedText = trimmedNonEmpty(payload.ocrText).map { String($0.prefix(2000)) } ?? ""
        guard value("upshot:captureId") == identifier,
              value("upshot:category") == (trimmedNonEmpty(payload.category) ?? ""),
              value("dc:title") == (trimmedNonEmpty(payload.title ?? payload.source?.windowTitle) ?? ""),
              value("dc:description") == expectedText else { return false }
        let fields = read(at: url)
        let tags = fields["xmp"]?["subjects"]?.arrayValue?.compactMap(\.stringValue) ?? []
        return Set(tags) == Set(combinedTags(for: payload))
    }

    private static func writeXMP(_ payload: CaptureFileMetadataPayload, to url: URL) -> XMPWriteResult {
        guard let originalIdentity = ScreenshotFileIdentity.read(url),
              let originalDate = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return .failed }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source) else {
            return .failed
        }
        let frameCount = CGImageSourceGetCount(source)
        let contentType = UTType(type as String)
        let isPNG = contentType?.conforms(to: .png) == true
        if isPNG && frameCount > 1 {
            return .unsupported(type: type as String, reason: "animated_png_unsupported")
        }
        if contentType?.conforms(to: .gif) == true {
            return .unsupported(type: type as String, reason: "unsupported_format")
        }
        let destinationTypes = CGImageDestinationCopyTypeIdentifiers() as NSArray
        guard destinationTypes.contains(type as String) else {
            return .unsupported(type: type as String, reason: "unsupported_format")
        }
        let metadata: CGMutableImageMetadata
        if let existing = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
           let mutable = CGImageMetadataCreateMutableCopy(existing) {
            metadata = mutable
        } else {
            metadata = CGImageMetadataCreateMutable()
        }

        CGImageMetadataRegisterNamespaceForPrefix(
            metadata,
            upshotNamespace as CFString,
            upshotPrefix as CFString,
            nil
        )

        CGImageMetadataSetValueWithPath(metadata, nil, "xmp:CreatorTool" as CFString, "Upshot" as CFString)

        if let title = trimmedNonEmpty(payload.title ?? payload.source?.windowTitle) {
            CGImageMetadataRemoveTagWithPath(metadata, nil, "dc:title" as CFString)
            CGImageMetadataSetValueWithPath(metadata, nil, "dc:title" as CFString, title as CFString)
        }
        if let ocr = trimmedNonEmpty(payload.ocrText) {
            let summary = ocr.count > 2000 ? String(ocr.prefix(2000)) : ocr
            CGImageMetadataRemoveTagWithPath(metadata, nil, "dc:description" as CFString)
            CGImageMetadataSetValueWithPath(metadata, nil, "dc:description" as CFString, summary as CFString)
        }

        let tags = combinedTags(for: payload)
        if !tags.isEmpty {
            CGImageMetadataRemoveTagWithPath(metadata, nil, "dc:subject" as CFString)
            CGImageMetadataSetValueWithPath(metadata, nil, "dc:subject" as CFString, tags as CFArray)
        }

        let customFields: [(String, String?)] = [
            ("captureId", payload.captureID),
            ("appName", payload.source?.appName),
            ("bundleIdentifier", payload.source?.bundleIdentifier),
            ("windowTitle", payload.source?.windowTitle),
            ("url", payload.source?.url),
            ("domain", payload.source?.domain),
            ("documentPath", payload.source?.documentPath),
            ("repoName", payload.source?.repoName),
            ("repoRoot", payload.source?.repoRoot),
            ("gitBranch", payload.source?.gitBranch),
            ("category", payload.category),
        ]
        for (field, value) in customFields {
            guard let clean = trimmedNonEmpty(value) else { continue }
            setStringTag(
                metadata,
                namespace: upshotNamespace as CFString,
                prefix: upshotPrefix as CFString,
                path: "\(upshotPrefix):\(field)",
                value: clean
            )
        }

        let directory = url.deletingLastPathComponent()
        let stagingURL = directory.appendingPathComponent(".Upshot-meta-\(UUID().uuidString)-\(url.lastPathComponent)")
        defer { try? FileManager.default.removeItem(at: stagingURL) }

        let method = isPNG ? "png_lossless_reencode" : "lossless_copy"
        guard let destination = CGImageDestinationCreateWithURL(stagingURL as CFURL, type, max(frameCount, 1), nil) else {
            AppLog.event("library", "screenshot_xmp_write_failed", fields: [
                "file": url.lastPathComponent,
                "method": method,
                "error": "destination_unavailable",
            ])
            return .failed
        }
        if isPNG {
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                AppLog.event("library", "screenshot_xmp_write_failed", fields: [
                    "file": url.lastPathComponent,
                    "method": method,
                    "error": "image_decode_failed",
                ])
                return .failed
            }
            var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
            properties.removeValue(forKey: kCGImagePropertyExifDictionary)
            properties.removeValue(forKey: kCGImagePropertyTIFFDictionary)
            CGImageDestinationAddImageAndMetadata(destination, image, metadata, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                AppLog.event("library", "screenshot_xmp_write_failed", fields: [
                    "file": url.lastPathComponent,
                    "method": method,
                    "error": "finalize_failed",
                ])
                return .failed
            }
        } else {
            let options: [CFString: Any] = [
                kCGImageDestinationMetadata: metadata,
                kCGImageDestinationMergeMetadata: true,
            ]
            var copyError: Unmanaged<CFError>?
            guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, &copyError) else {
                let err = copyError?.takeRetainedValue()
                if let err,
                   CFErrorGetDomain(err) as String == NSOSStatusErrorDomain,
                   CFErrorGetCode(err) == 2 {
                    return .unsupported(type: type as String, reason: "unsupported_format")
                }
                AppLog.event("library", "screenshot_xmp_write_failed", fields: [
                    "file": url.lastPathComponent,
                    "method": method,
                    "error": err.map { String(describing: $0) } ?? "unknown",
                ])
                return .failed
            }
        }

        var coordinationError: NSError?
        var replacementSucceeded = false
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { destinationURL in
            guard ScreenshotFileIdentity.read(destinationURL) == originalIdentity else {
                AppLog.event("library", "screenshot_xmp_write_skipped", fields: [
                    "file": url.lastPathComponent, "method": method, "reason": "file_changed_during_metadata_write"
                ])
                return
            }
            do {
                try FileManager.default.setAttributes([.modificationDate: originalDate], ofItemAtPath: stagingURL.path)
                _ = try FileManager.default.replaceItemAt(destinationURL, withItemAt: stagingURL)
                replacementSucceeded = true
            } catch {
                AppLog.event("library", "screenshot_xmp_replace_failed", fields: [
                    "file": url.lastPathComponent, "error": AppLog.error(error)
                ])
            }
        }
        if let coordinationError {
            AppLog.event("library", "screenshot_xmp_replace_failed", fields: [
                "file": url.lastPathComponent, "error": AppLog.error(coordinationError)
            ])
        }
        return replacementSucceeded ? .written(method: method) : .failed
    }

    private static func writeSpotlightAttributes(_ payload: CaptureFileMetadataPayload, to url: URL) -> Bool {
        var wroteAttribute = false
        var whereFroms: [String] = []
        if let pageURL = trimmedNonEmpty(payload.source?.url) {
            whereFroms.append(pageURL)
        }
        if let app = trimmedNonEmpty(payload.source?.appName) {
            whereFroms.append(app)
        }
        if !whereFroms.isEmpty {
            wroteAttribute = writeStringArrayXattr(whereFroms, name: whereFromsAttr, at: url)
        }

        let tags = combinedTags(for: payload)
        if !tags.isEmpty {
            let wroteKeywords = writeStringArrayXattr(tags, name: keywordsAttr, at: url)
            wroteAttribute = wroteKeywords || wroteAttribute
        }
        return wroteAttribute
    }

    private static func combinedTags(for payload: CaptureFileMetadataPayload) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        func append(_ raw: String?) {
            guard let clean = trimmedNonEmpty(raw) else { return }
            let key = clean.lowercased()
            if seen.insert(key).inserted {
                result.append(clean)
            }
        }
        append(payload.category)
        append(payload.source?.appName)
        append(payload.source?.domain)
        append(payload.source?.repoName)
        for keyword in payload.keywords {
            append(keyword)
        }
        return result
    }

    private static func setStringTag(_ metadata: CGMutableImageMetadata, namespace: CFString, prefix: CFString, path: String, value: String) {
        let name = path.split(separator: ":").last.map(String.init) ?? path
        guard let tag = CGImageMetadataTagCreate(namespace, prefix, name as CFString, .string, value as CFString) else { return }
        CGImageMetadataSetTagWithPath(metadata, nil, path as CFString, tag)
    }

    private static func writeStringArrayXattr(_ values: [String], name: String, at url: URL) -> Bool {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0) else {
            return false
        }
        return data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return false }
            return setxattr(url.path, name, base, buffer.count, 0, 0) == 0
        }
    }

    private static func readStringArrayXattr(_ name: String, at url: URL) -> [String]? {
        let size = getxattr(url.path, name, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let readCount = data.withUnsafeMutableBytes { buffer -> Int in
            guard let base = buffer.baseAddress else { return -1 }
            return getxattr(url.path, name, base, size, 0, 0)
        }
        guard readCount > 0 else { return nil }
        let plist = try? PropertyListSerialization.propertyList(from: data.prefix(readCount), options: [], format: nil)
        return plist as? [String]
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
