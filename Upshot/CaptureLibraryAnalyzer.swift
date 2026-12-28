@preconcurrency import AVFoundation
import CoreGraphics
import FoundationModels
import ImageIO
import Vision

nonisolated enum CaptureLibraryAnalyzer {
    struct Result: Sendable {
        var analysis: CaptureAnalysis
        var featurePrint: Data?
    }

    private static let readingSize = 3200
    private static let promptTextLimit = 1800
    private static let promptTranscriptLimit = 600

    static func read(_ item: CaptureLibraryItem, previous: CaptureAnalysis?) async -> Result? {
        let identity = ScreenshotFileIdentity.read(item.fileURL)
        let pixelFingerprint = item.isVideo ? nil : CaptureImageFingerprint.pixels(at: item.fileURL)
        let canReusePrevious = previous?.fingerprint == item.thumbnailKey && (item.isVideo || previous?.matchesSource(at: item.fileURL) == true)
        let frames: [CGImage]
        do {
            frames = try await readFrames(item)
        } catch is CancellationError {
            return nil
        } catch where !FileManager.default.fileExists(atPath: item.fileURL.path) {
            AppLog.event("library", "capture_library_capture_deleted_before_analysis", fields: ["id": AppLog.identifier(String(describing: item.id))])
            return nil
        } catch {
            AppLog.event("library", "capture_library_capture_failed", fields: ["error": AppLog.error(error), "id": AppLog.identifier(String(describing: item.id))])
            return nil
        }
        guard let primary = frames.first else { return nil }
        guard !Task.isCancelled else { return nil }

        var lines: [CaptureTextLine] = []
        var seen = Set<String>()
        var needsTextRecognitionRetry = false
        for (index, frame) in frames.enumerated() {
            guard !Task.isCancelled else { return nil }
            guard frame.width > 2, frame.height > 2 else {
                needsTextRecognitionRetry = true
                AppLog.event("library", "capture_library_text_recognition_skipped_image_too_small", fields: [
                    "frame": String(index), "height": String(frame.height),
                    "id": AppLog.identifier(item.id), "width": String(frame.width)
                ])
                continue
            }
            let recognized: [ImageTextLine]
            do {
                let result = try await ImageTextRecognizer.recognizeLibraryLines(in: frame)
                recognized = result.lines
                needsTextRecognitionRetry = needsTextRecognitionRetry || result.needsBoundsRetry
            } catch is CancellationError {
                return nil
            } catch {
                needsTextRecognitionRetry = true
                AppLog.event("library", "capture_library_text_recognition_failed", fields: ["error": AppLog.error(error), "frame": String(describing: index), "id": AppLog.identifier(String(describing: item.id))])
                continue
            }
            for line in recognized where index == 0 || seen.insert(line.text).inserted {
                lines.append(CaptureTextLine(text: line.text, box: index == 0 ? line.bounds : nil))
                seen.insert(line.text)
            }
        }
        guard !Task.isCancelled else { return nil }
        AppLog.event("library", "capture_library_text_recognition_completed", fields: ["id": AppLog.identifier(String(describing: item.id)), "lines": String(describing: lines.count)])

        let featurePrint = try? makeFeaturePrint(of: primary)
        var analysis = CaptureAnalysis(id: item.id, fingerprint: item.thumbnailKey)
        analysis.modelDeclined = canReusePrevious && previous?.modelDeclined == true
        analysis.lines = CaptureTextLines(lines)
        analysis.textRecognitionNeedsRetry = needsTextRecognitionRetry
        if needsTextRecognitionRetry, lines.isEmpty, let previous, canReusePrevious {
            analysis.lines = previous.lines
        }
        analysis.transcript = item.session.flatMap(transcript)
        analysis.hasFeaturePrint = featurePrint != nil
        let traits = CaptureVisualTraits.measure(primary)
        analysis.appearance = traits.appearance
        analysis.colors = traits.colors
        analysis.imageLabels = traits.imageLabels
        var authoritative: Set<String> = []
        if !needsTextRecognitionRetry { authoritative.formUnion(["ocr_text", "category"]) }
        if traits.colorsSucceeded { authoritative.formUnion(["appearance", "colors"]) }
        if traits.labelsSucceeded { authoritative.insert("image_labels") }
        analysis.authoritativeSearchFields = authoritative
        if canReusePrevious { analysis.historicalSearch = previous?.historicalSearch }
        analysis.retireHistoricalFields(authoritative)
        if let previous, previous.classifier == .model, canReusePrevious {
            analysis.category = previous.category
            analysis.title = previous.title
            analysis.keywords = previous.keywords
            analysis.platform = previous.platform
            analysis.interfaceKind = previous.interfaceKind
            analysis.visualDescription = previous.visualDescription
            analysis.classifier = previous.version == CaptureAnalysis.currentVersion ? .model : .rules
        } else {
            analysis.category = CaptureCategoryRules.category(source: item.source, text: analysis.text, isVideo: item.isVideo)
            analysis.classifier = .rules
        }
        if !item.isVideo {
            analysis.pixelFingerprint = pixelFingerprint
            guard let identity, identity.matchesSource(at: item.fileURL, pixelFingerprint: pixelFingerprint) else { return nil }
            analysis.sourceIdentity = ScreenshotFileIdentity.read(item.fileURL)
        }
        return Result(analysis: analysis, featurePrint: featurePrint)
    }

    static func sort(_ analysis: CaptureAnalysis, item: CaptureLibraryItem) async -> CaptureAnalysis {
        var analysis = analysis
        let image: CGImage?
        do {
            image = try await readFrames(item, framesForVideo: 1).first
        } catch is CancellationError {
            return analysis
        } catch where !FileManager.default.fileExists(atPath: item.fileURL.path) {
            AppLog.event("library", "capture_library_capture_deleted_during_classification", fields: ["id": AppLog.identifier(String(describing: item.id))])
            return analysis
        } catch {
            AppLog.event("library", "capture_library_capture_failed_during_classification", fields: ["error": AppLog.error(error), "id": AppLog.identifier(String(describing: item.id))])
            image = nil
        }
        await classify(&analysis, item: item, image: image)
        return analysis
    }

    static var isModelAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    private static func readFrames(_ item: CaptureLibraryItem, framesForVideo: Int = 3) async throws -> [CGImage] {
        if item.isVideo {
            let asset = AVURLAsset(url: item.fileURL)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 1920, height: 1920)
            let tolerance = CMTime(seconds: 1, preferredTimescale: 600)
            generator.requestedTimeToleranceBefore = tolerance
            generator.requestedTimeToleranceAfter = tolerance
            let duration = item.duration ?? 0
            let fractions = [0, 0.5, 0.9].prefix(duration > 2 ? framesForVideo : 1)
            var frames: [CGImage] = []
            for fraction in fractions {
                try Task.checkCancellation()
                let time = CMTime(seconds: duration * fraction, preferredTimescale: 600)
                do {
                    frames.append(try await generator.image(at: time).image)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    AppLog.event("library", "capture_library_frame_extraction_failed", fields: ["error": AppLog.error(error), "fraction": String(describing: fraction), "id": AppLog.identifier(String(describing: item.id))])
                }
            }
            return frames
        }
        guard let source = CGImageSourceCreateWithURL(item.fileURL as CFURL,
            [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: readingSize
              ] as CFDictionary) else { throw TextRecognitionError.imageUnavailable }
        return [image]
    }

    private static func makeFeaturePrint(of image: CGImage) throws -> Data? {
        let request = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let observation = request.results?.first else { return nil }
        return try NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true)
    }

    private static func transcript(_ session: RecordingSession) -> String? {
        struct Captions: Decodable {
            struct Cue: Decodable { var text: String }
            var subtitleCues: [Cue]?
        }
        for url in [session.draftDocumentURL, session.editDocumentURL] {
            guard let data = try? Data(contentsOf: url),
                  let cues = (try? JSONDecoder().decode(Captions.self, from: data))?.subtitleCues,
                  !cues.isEmpty else { continue }
            return cues.map(\.text).joined(separator: " ")
        }
        return nil
    }

    @Generable
    struct Insight {
        @Guide(description: "The one category that best describes what the capture shows.")
        var category: Category
        @Guide(description: "A specific title of two to six words for what the capture shows, such as 'Stripe payout settings' or 'Swift build error in Xcode'. Plain words, no quotes or trailing period.")
        var title: String
        @Guide(description: "Lowercase search keywords for topics, products, people or document types the capture is about.", .maximumCount(5))
        var keywords: [String]
    }

    @Generable
    struct ImageInsight {
        @Guide(description: "The one category that best describes what the capture shows.")
        var category: Category
        @Guide(description: "A specific title of two to six words for what the capture shows, such as 'Stripe payout settings' or 'Swift build error in Xcode'. Plain words, no quotes or trailing period.")
        var title: String
        @Guide(description: "Lowercase search keywords for topics, products, people or document types the capture is about.", .maximumCount(5))
        var keywords: [String]
        @Guide(description: "The platform whose interface the capture shows.")
        var platform: Platform
        @Guide(description: "How much of an interface the capture shows.")
        var interfaceKind: InterfaceKind
        @Guide(description: "One sentence of 12 to 30 words describing how the capture looks: its layout, main colors, controls, icons and imagery, such as 'Dark settings window with a left sidebar of icons and a list of toggle switches'. Describe what is visible; do not quote long text.")
        var visualDescription: String
    }

    @Generable
    enum Category {
        case code, design, website, document, chat, email, data, error, receipt, social, media, settings, other
    }

    @Generable
    enum Platform {
        case macos, ios, ipados, android, web, none
    }

    @Generable
    enum InterfaceKind {
        case fullScreen, window, panel, dialog, menu, notification, deviceScreen, notInterface
    }

    private struct Classification {
        var category: String
        var title: String
        var keywords: [String]
        var platform: CapturePlatform?
        var interfaceKind: CaptureInterfaceKind?
        var visualDescription: String?
    }

    private static let instructions = """
        You file screenshots and screen recordings in a person's capture library so they can find them later. \
        You are given the app a capture came from, its window title and the text recognized in it. \
        Describe only what the details support; never invent names, numbers or products. \
        When the capture itself is attached, judge its platform and interface kind from what the image shows, \
        not from words in its text.
        """

    private static func classify(_ analysis: inout CaptureAnalysis, item: CaptureLibraryItem, image: CGImage?) async {
        let text = analysis.text
        let rules = CaptureCategoryRules.category(source: item.source, text: text, isVideo: item.isVideo)
        guard isModelAvailable, !Task.isCancelled else {
            analysis.category = rules
            analysis.classifier = .rules
            return
        }
        let seenImage = visionCapable ? image : nil
        var insight: Classification?
        var imageError: String?
        var retryOutcome = "not_needed"
        do {
            do {
                insight = try await respond(analysis: analysis, item: item, image: seenImage)
            } catch is CancellationError {
                return
            } catch {
                guard seenImage != nil else { throw error }
                imageError = AppLog.error(error)
                guard !Task.isCancelled else { throw CancellationError() }
                guard !isSafetyRefusal(error) else {
                    retryOutcome = "skipped_safety_refusal"
                    throw error
                }
                retryOutcome = "failed"
                insight = try await respond(analysis: analysis, item: item, image: nil)
                retryOutcome = "succeeded"
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            AppLog.event("library", "capture_library_classification_failed", fields: [
                "error": AppLog.error(error), "id": AppLog.identifier(item.id),
                "with_image": String(seenImage != nil), "text_retry_outcome": retryOutcome
            ])
        }
        if let imageError {
            AppLog.event("library", "capture_library_image_classification_fallback", fields: [
                "error": imageError, "id": AppLog.identifier(item.id),
                "text_retry_outcome": retryOutcome, "classification_outcome": insight == nil ? "failed" : "succeeded"
            ])
        }
        if let insight {
            analysis.category = CaptureCategory(rawValue: insight.category) ?? rules
            let title = insight.title.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            analysis.title = title.isEmpty ? nil : title
            analysis.keywords = Array(Set(insight.keywords.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty })).sorted()
            analysis.platform = CapturePlatform.resolved(insight.platform, bundleIdentifier: item.source?.bundleIdentifier)
            analysis.interfaceKind = insight.interfaceKind
            let description = insight.visualDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
            analysis.visualDescription = description?.isEmpty == false ? description : nil
            analysis.classifier = .model
            analysis.modelDeclined = false
            var replaced: Set<String> = ["category", "ai_title", "keywords"]
            if seenImage != nil, retryOutcome != "succeeded" {
                replaced.formUnion(["platform", "interface_kind", "visual_description"])
            }
            analysis.retireHistoricalFields(replaced)
        } else {
            analysis.category = rules
            analysis.classifier = .rules
            analysis.modelDeclined = true
        }
    }

    private static func promptText(analysis: CaptureAnalysis, item: CaptureLibraryItem, describesImage: Bool) -> String {
        var parts = ["Capture: \(item.isVideo ? "screen recording" : "screenshot")"]
        if let source = item.source {
            parts.append("App: \(source.appName)")
            if let window = source.windowTitle { parts.append("Window title: \(window)") }
        }
        let text = analysis.text
        parts.append(text.isEmpty
            ? "Text in the capture: none"
            : "Text in the capture, possibly partial:\n\(text.prefix(promptTextLimit))")
        if let transcript = analysis.transcript {
            parts.append("Narration: \(transcript.prefix(promptTranscriptLimit))")
        }
        parts.append("Categories:\n" + CaptureCategory.allCases.map { "- \($0.rawValue): \($0.guidance)" }.joined(separator: "\n"))
        if describesImage {
            parts.append("Platforms:\n" + CapturePlatform.modelChoices.map { "- \($0): \($0.guidance)" }.joined(separator: "\n"))
            parts.append("Interface kinds:\n" + CaptureInterfaceKind.allCases.map { "- \($0): \($0.guidance)" }.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }

    private static func respond(analysis: CaptureAnalysis, item: CaptureLibraryItem, image: CGImage?) async throws -> Classification {
        let session = LanguageModelSession(instructions: instructions)
        let options = GenerationOptions(temperature: 0.2)
        if #available(macOS 27.0, *), let image {
            let prompt = promptText(analysis: analysis, item: item, describesImage: true)
            let insight = try await session.respond(generating: ImageInsight.self, options: options) {
                prompt
                Attachment(image).label("The capture")
            }.content
            return Classification(
                category: String(describing: insight.category),
                title: insight.title,
                keywords: insight.keywords,
                platform: CapturePlatform.modelChoices.first { "\($0)" == String(describing: insight.platform) },
                interfaceKind: CaptureInterfaceKind.allCases.first { "\($0)" == String(describing: insight.interfaceKind) },
                visualDescription: insight.visualDescription
            )
        }
        let prompt = promptText(analysis: analysis, item: item, describesImage: false)
        let insight = try await session.respond(to: prompt, generating: Insight.self, options: options).content
        return Classification(category: String(describing: insight.category), title: insight.title, keywords: insight.keywords)
    }

    private static func isSafetyRefusal(_ error: Error) -> Bool {
        if #available(macOS 27.0, *), let error = error as? LanguageModelError {
            switch error {
            case .guardrailViolation, .refusal: return true
            default: break
            }
        }
        if let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .guardrailViolation, .refusal: return true
            default: break
            }
        }
        return false
    }

    private static var visionCapable: Bool {
        if #available(macOS 27.0, *) {
            return SystemLanguageModel.default.capabilities.contains(.vision)
        }
        return false
    }
}
