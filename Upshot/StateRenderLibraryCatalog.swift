import AppKit
import SwiftUI

enum StateRenderLibraryCatalog {
    private struct LibraryFixture {
        var items: [CaptureLibraryItem]
        var analyses: [String: CaptureAnalysis] = [:]
        var deferredAnalyses: [String: CaptureAnalysis] = [:]
        var unsortedExistingCount = 0
        var readingCount = 0
    }

    static func states(fixtures: StateRenderFixtures) -> [StateRenderDefinition] {
        let variants = [
            "grid", "list", "empty", "screenshots-empty", "recordings-empty",
            "search", "search-empty", "inspector", "no-selection", "multi-selection",
            "screenshots", "recordings", "categories", "category", "app", "scope-empty",
            "selected-analyzed", "selected-recording", "selected-shared", "list-selected",
            "sort-offer", "indexing", "busy", "categories-collapsed", "update-available",
            "historical-search-pending", "historical-search-failed", "historical-search-completed-ocr"
        ]
        return variants.map { variant in
            StateRenderDefinition("library-\(variant)", source: "CaptureLibraryView", marker: "struct CaptureLibraryView",
                                  size: CGSize(width: 1280, height: 850)) {
                AnyView(try makeView(variant: variant, fixtures: fixtures))
            }
        }
    }

    private static func makeView(variant: String, fixtures: StateRenderFixtures) throws -> CaptureLibraryView {
        let defaults = UpshotStorage.defaults
        let model = CaptureLibraryModel.shared
        let historicalSearch = variant.hasPrefix("historical-search-")
        let analyzed = ["categories", "category", "scope-empty", "selected-analyzed", "search", "sort-offer", "indexing", "categories-collapsed", "app"].contains(variant)
        let fixture = variant.hasSuffix("empty") && !variant.hasPrefix("search") && variant != "scope-empty"
            ? LibraryFixture(items: [])
            : try libraryFixture(items: fixtures.items, analyzed: analyzed, variant: variant)
        defaults.set(analyzed || historicalSearch, forKey: UpshotPreferences.libraryAnalyzeCapturesKey)
        defaults.set(variant == "sort-offer" ? false : true, forKey: UpshotPreferences.librarySortExistingKey)
        defaults.set(false, forKey: UpshotPreferences.librarySortOfferDismissedKey)
        defaults.set(variant != "categories-collapsed", forKey: "captureLibrary.categoriesExpanded")
        defaults.set(true, forKey: "captureLibrary.appsExpanded")
        defaults.set(variant.hasPrefix("list") ? "list" : "grid", forKey: "captureLibrary.layout")
        let showsInspector = historicalSearch || variant.hasPrefix("inspector") || variant.hasPrefix("selected") || variant == "no-selection" || ["multi-selection", "categories", "sort-offer", "indexing", "list-selected", "search"].contains(variant)
        defaults.set(showsInspector, forKey: "captureLibrary.inspectorVisible")
        CaptureLibraryIndex.shared.installRenderAnalyses(fixture.analyses, unsortedExistingCount: fixture.unsortedExistingCount, readingCount: fixture.readingCount, deferredAnalyses: fixture.deferredAnalyses)
        model.installRenderItems(fixture.items)
        model.operationTitle = variant == "busy" ? "Exporting 2 captures…" : nil
        let screenshot = fixture.items.first { !$0.isVideo && $0.source != nil }
        switch variant {
        case "screenshots", "screenshots-empty": model.scope = .kind(.screenshots)
        case "recordings", "recordings-empty": model.scope = .kind(.recordings)
        case "category": model.scope = .category(.design)
        case "scope-empty": model.scope = .category(.receipt)
        case "app": model.scope = .app("com.apple.Safari")
        case "search": model.searchText = "Release"
        case "search-empty": model.searchText = "No matching capture"
        case "historical-search-pending", "historical-search-failed", "historical-search-completed-ocr": model.searchText = "Archived capture text"
        default: break
        }
        switch variant {
        case "inspector", "selected-analyzed", "categories", "sort-offer", "indexing", "list-selected", "search", "historical-search-pending", "historical-search-failed", "historical-search-completed-ocr":
            if let screenshot { model.selection = [screenshot.id] }
        case "selected-recording":
            if let recording = fixture.items.first(where: { $0.session != nil }) { model.selection = [recording.id] }
        case "selected-shared":
            if let shared = fixture.items.first(where: { $0.cloudURL != nil }) { model.selection = [shared.id] }
        case "multi-selection", "busy":
            model.selection = Set(fixture.items.prefix(2).map(\.id))
        default: break
        }
        return CaptureLibraryView(presentedUpdateVersion: variant == "update-available" ? "2.4" : nil)
    }

    private static func libraryFixture(items: [CaptureLibraryItem], analyzed: Bool, variant: String) throws -> LibraryFixture {
        let sources: [String: CaptureSource] = [
            "Release Overview": CaptureSource(bundleIdentifier: "com.apple.Safari", appName: "Safari", windowTitle: "Release Overview – Upshot Release"),
            "Capture Workflow": CaptureSource(bundleIdentifier: "com.apple.Preview", appName: "Preview", windowTitle: "Capture Workflow.pdf"),
            "Design Review": CaptureSource(bundleIdentifier: "com.apple.Safari", appName: "Safari", windowTitle: "Design Review"),
            "Project Notes": CaptureSource(bundleIdentifier: "com.apple.Notes", appName: "Notes", windowTitle: "Project Notes")
        ]
        let categories: [String: CaptureCategory] = [
            "Release Overview": .website, "Capture Workflow": .document, "Design Review": .design, "Project Notes": .document
        ]
        var fixture = LibraryFixture(items: [])
        var sharedAssigned = false
        for item in items {
            let baseName = (item.name as NSString).deletingPathExtension
            let source = item.isVideo ? item.source : sources[baseName] ?? item.source
            let isShared = variant == "selected-shared" && !sharedAssigned && !item.isVideo && sources[baseName] != nil
            if isShared { sharedAssigned = true }
            let fixtureItem = CaptureLibraryItem(
                id: item.id, historyIDs: item.historyIDs, name: item.name, fileURL: item.fileURL, session: item.session,
                createdAt: item.createdAt, modifiedAt: item.modifiedAt, pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight,
                duration: item.duration, isVideo: item.isVideo, hasEdits: item.hasEdits || isShared, hasDraft: item.hasDraft || isShared,
                cloudURL: isShared ? "https://captures.example.com/release-overview" : item.cloudURL, source: source, thumbnailKey: item.thumbnailKey
            )
            fixture.items.append(fixtureItem)
            guard analyzed else { continue }
            let category = item.isVideo ? CaptureCategory.media : categories[baseName] ?? .other
            fixture.analyses[item.id] = CaptureAnalysis(
                id: item.id,
                fingerprint: item.thumbnailKey,
                lines: item.isVideo ? CaptureTextLines() : textLines(title: baseName),
                transcript: item.isVideo ? "This walkthrough shows how a capture moves from the selection to the shared link." : nil,
                category: category,
                title: item.isVideo ? "Capture walkthrough" : "\(baseName) review",
                keywords: item.isVideo ? ["walkthrough", "capture"] : ["review", "release"],
                classifier: .rules
            )
        }
        if variant == "sort-offer" { fixture.unsortedExistingCount = 1_284 }
        if variant == "indexing", let first = fixture.items.first(where: { !$0.isVideo && $0.source != nil }) {
            fixture.readingCount = 3
            fixture.analyses[first.id] = nil
        }
        if variant.hasPrefix("historical-search-") {
            guard let item = fixture.items.first(where: { !$0.isVideo && $0.source != nil }),
                  let identity = ScreenshotFileIdentity.read(item.fileURL) else {
                throw StateRenderFailure(message: "Historical-search fixture image is unavailable")
            }
            let completedOCR = variant.hasSuffix("completed-ocr")
            let indexedFields = completedOCR
                ? ["ai_title": "Archived capture text", "keywords": "archive review", "visual_description": "Archived capture description"]
                : ["ocr_text": "Archived capture text", "ai_title": "Archived capture title", "keywords": "archive review", "visual_description": "Archived capture description"]
            let historical = CaptureHistoricalSearch(text: completedOCR ? "" : "Archived capture text",
                state: completedOCR ? .completed : variant.hasSuffix("failed") ? .failed : .running,
                observedIdentity: identity, indexedFields: indexedFields,
                libraryFields: completedOCR ? ["ai_title": "Archived capture text", "keywords": "archive review"]
                    : ["ocr_text": "Archived capture text", "ai_title": "Archived capture title", "keywords": "archive review"])
            var analysis = CaptureAnalysis(id: item.id, fingerprint: item.thumbnailKey)
            if completedOCR {
                analysis.lines = textLines(title: "Current capture text")
                analysis.textRecognitionNeedsRetry = false
                analysis.sourceIdentity = identity
                analysis.historicalSearch = historical
                fixture.analyses[item.id] = analysis
            } else {
                analysis.deferredAnalysis = CaptureDeferredAnalysis(identity: identity, originalIndexSaveTime: item.createdAt,
                    reason: "render_fixture", historicalSearch: historical)
                fixture.deferredAnalyses[item.id] = analysis
            }
            fixture.readingCount = variant.hasSuffix("pending") ? 1 : 0
            if variant.hasSuffix("failed"),
               let other = fixture.items.first(where: { $0.id != item.id && !$0.isVideo }),
               let otherIdentity = ScreenshotFileIdentity.read(other.fileURL) {
                var active = CaptureAnalysis(id: other.id, fingerprint: other.thumbnailKey)
                active.deferredAnalysis = CaptureDeferredAnalysis(identity: otherIdentity,
                    originalIndexSaveTime: other.createdAt, reason: "render_fixture", automaticRecognitionState: .running)
                fixture.analyses[other.id] = nil
                fixture.deferredAnalyses[other.id] = active
                fixture.readingCount = 1
            }
        }
        return fixture
    }

    private static func textLines(title: String) -> CaptureTextLines {
        CaptureTextLines([
            CaptureTextLine(text: "UPSHOT / RELEASE", box: CGRect(x: 0.172, y: 0.124, width: 0.15, height: 0.024)),
            CaptureTextLine(text: title, box: CGRect(x: 0.102, y: 0.244, width: 0.28, height: 0.062)),
            CaptureTextLine(text: "Capture, annotate, and share a clear view of the work.", box: CGRect(x: 0.103, y: 0.326, width: 0.41, height: 0.03)),
            CaptureTextLine(text: "Screenshots", box: CGRect(x: 0.119, y: 0.446, width: 0.11, height: 0.035)),
            CaptureTextLine(text: "Recordings", box: CGRect(x: 0.392, y: 0.446, width: 0.1, height: 0.035)),
            CaptureTextLine(text: "Review", box: CGRect(x: 0.666, y: 0.446, width: 0.065, height: 0.035)),
            CaptureTextLine(text: "Ready for review", box: CGRect(x: 0.103, y: 0.735, width: 0.14, height: 0.034)),
            CaptureTextLine(text: "Every capture keeps its context.", box: CGRect(x: 0.103, y: 0.79, width: 0.21, height: 0.028))
        ])
    }
}
