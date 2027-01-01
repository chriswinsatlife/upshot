import Accelerate
import AppKit
import CryptoKit
import Observation
import Vision

@MainActor
@Observable
final class CaptureLibraryIndex {
    static let shared = CaptureLibraryIndex()

    private(set) var analyses: [String: CaptureAnalysis] = [:]
    private var deferredAnalyses: [String: CaptureAnalysis] = [:]
    var historicalSearch: [String: CaptureHistoricalSearch] {
        let records = analyses.merging(deferredAnalyses, uniquingKeysWith: { _, deferred in deferred })
            .filter { $0.value.historicalSearch != nil || $0.value.deferredAnalysis?.historicalSearch != nil }
        guard !records.isEmpty else { return [:] }
        let owners = Dictionary(ScreenshotHistoryStore.shared.items.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [String: CaptureHistoricalSearch] = [:]
        for (id, analysis) in records {
            guard var historical = analysis.historicalSearch ?? analysis.deferredAnalysis?.historicalSearch else { continue }
            if latestItems != nil, latestItemsByID[id] == nil { continue }
            guard let identity = historical.observedIdentity ?? analysis.deferredAnalysis?.identity,
                  let separator = analysis.fingerprint.lastIndex(of: ":"),
                  let owner = owners[id], !owner.hasEdits,
                  owner.url.standardizedFileURL == URL(fileURLWithPath: String(analysis.fingerprint[..<separator])).standardizedFileURL else { continue }
            historical.observedIdentity = identity
            historical.pixelFingerprint = analysis.pixelFingerprint
            result[id] = historical
        }
        return result
    }
    @ObservationIgnored private var deferredRequests: [String: Task<Bool, Never>] = [:]

    private(set) var revision = 0

    private(set) var readingCount = 0
    private(set) var sortingCount = 0

    private(set) var unsortedExistingCount = 0

    var pendingCount: Int { readingCount + sortingCount }

    @ObservationIgnored private let store = CaptureLibraryIndexStore(
        directory: ScreenshotHistoryStore.applicationSupportDirectory.appendingPathComponent("Library Index", isDirectory: true)
    )

    @ObservationIgnored private(set) var isLoaded = false
    @ObservationIgnored private var latestItems: [CaptureLibraryItem]?
    @ObservationIgnored private var latestItemsByID: [String: CaptureLibraryItem] = [:]
    @ObservationIgnored private var skippedRecordIDs: Set<String> = []
    @ObservationIgnored private var readQueue: [CaptureLibraryItem] = []
    @ObservationIgnored private var sortQueue: [CaptureLibraryItem] = []

    @ObservationIgnored private var inFlight: CaptureLibraryItem?
    private var readingCaptureIDs: Set<String> = []

    @ObservationIgnored private var unreadable: Set<String> = []
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var unpublished: [String: CaptureAnalysis] = [:]
    @ObservationIgnored private var removedIDs: Set<String> = []
    @ObservationIgnored private var publishTask: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var auditedIdentities: [String: ScreenshotFileIdentity] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    private init() {}

    func analysis(for item: CaptureLibraryItem) -> CaptureAnalysis? {
        analyses[item.id].flatMap { item.isVideo || $0.fingerprint == item.thumbnailKey ? $0 : nil }
    }

    func isReadingText(for id: String) -> Bool {
        readingCaptureIDs.contains(id)
    }

    func start() {
        guard !started else { return }
        started = true
        observeHistory()
        load()
    }

    func ensureLoaded() async {
        start()
        if isLoaded { return }
        if let loadTask {
            await loadTask.value
            return
        }
        load()
        if let loadTask {
            await loadTask.value
        }
    }

    func libraryDidOpen() {
        load()
    }

    func libraryDidClose() {
        Task { await store.forgetFeaturePrints() }
    }

    private func load() {
        guard started, !isLoaded, loadTask == nil else { return }
        loadTask = Task {
            defer { loadTask = nil }
            do {
            let loaded = try await store.loadAll()
            var loadedCurrent = loaded.current
            var loadedDeferred = loaded.deferred
            if !removedIDs.isEmpty {
                let stale = removedIDs.filter { loadedCurrent[$0] != nil || loadedDeferred[$0] != nil }
                for id in removedIDs {
                    loadedCurrent.removeValue(forKey: id)
                    loadedDeferred.removeValue(forKey: id)
                }
                if !stale.isEmpty {
                    let idsToRemove = Array(stale)
                    Task { await store.remove(ids: idsToRemove) }
                }
            }
            analyses = loadedCurrent
            skippedRecordIDs = (await store.skippedRecordIDs).subtracting(removedIDs)
            deferredAnalyses = loadedDeferred
            auditedIdentities = loaded.cohort
            isLoaded = true
            revision &+= 1
            CaptureLibraryModel.shared.indexDidChange(changed: Set(loadedCurrent.keys))
            CaptureSearchCoordinator.scheduleSync()
            if let latestItems { sync(latestItems) } else { CaptureLibraryModel.shared.refresh() }
            } catch {
                analyses = [:]
                deferredAnalyses = [:]
                CaptureLibraryModel.shared.errorMessage = "Library search is temporarily unavailable. Retry after its saved data can be read."
                AppLog.event("library", "capture_library_index_load_failed", fields: ["error": AppLog.error(error)])
            }
        }
    }

    func refreshSourceValidation() async {
        guard isLoaded else { return }
        let current = analyses
        let deferred = deferredAnalyses
        let validated = await store.validateSources(current: current, deferred: deferred)
        var changed: Set<String> = []
        for (id, original) in current where analyses[id] == original {
            if validated.current[id] != original { analyses[id] = validated.current[id]; changed.insert(id) }
        }
        for (id, original) in deferred where deferredAnalyses[id] == original {
            if validated.deferred[id] != original { deferredAnalyses[id] = validated.deferred[id]; changed.insert(id) }
        }
        if !changed.isEmpty {
            revision &+= 1
            CaptureLibraryModel.shared.indexDidChange(changed: changed)
        }
    }

    func settingsDidChange() {
        if let latestItems { sync(latestItems) }
    }

    func sortExistingCaptures() {
        UpshotStorage.defaults.set(true, forKey: UpshotPreferences.librarySortExistingKey)
        settingsDidChange()
    }

    func remove(ids: [String]) {
        let unique = Set(ids)
        guard !unique.isEmpty else { return }
        removedIDs.formUnion(unique)
        var removedPublished: Set<String> = []
        for id in unique {
            if analyses.removeValue(forKey: id) != nil {
                removedPublished.insert(id)
            }
            unpublished.removeValue(forKey: id)
            deferredAnalyses.removeValue(forKey: id)
            skippedRecordIDs.remove(id)
            latestItemsByID.removeValue(forKey: id)
        }
        if let currentItems = latestItems {
            latestItems = currentItems.filter { !unique.contains($0.id) }
        }
        readQueue.removeAll { unique.contains($0.id) }
        sortQueue.removeAll { unique.contains($0.id) }
        updateCounts()
        if !removedPublished.isEmpty {
            revision &+= 1
            CaptureLibraryModel.shared.indexDidChange(changed: removedPublished)
            CaptureSearchCoordinator.scheduleSync()
        }
        let idsToRemove = Array(unique)
        Task { await store.remove(ids: idsToRemove) }
    }

    private func isCurrentlyLive(_ id: String) -> Bool {
        !removedIDs.contains(id) && (latestItems == nil || latestItemsByID[id] != nil)
    }

    func sync(_ items: [CaptureLibraryItem]) {
        latestItems = items
        latestItemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let live = Set(items.lazy.map(\.id))
        removedIDs.subtract(live)
        guard isLoaded else { load(); return }

        if !items.isEmpty {
            let tracked = Set(analyses.keys).union(unpublished.keys).union(deferredAnalyses.keys)
            let gone = tracked.filter { !live.contains($0) }
            if !gone.isEmpty {
                var removedPublished = false
                for id in gone {
                    if analyses.removeValue(forKey: id) != nil { removedPublished = true }
                    unpublished.removeValue(forKey: id)
                    deferredAnalyses.removeValue(forKey: id)
                    skippedRecordIDs.remove(id)
                }
                readQueue.removeAll { gone.contains($0.id) }
                sortQueue.removeAll { gone.contains($0.id) }
                if removedPublished { revision &+= 1 }
                let idsToRemove = Array(gone)
                Task { await store.remove(ids: idsToRemove) }
            }
        }
        guard UpshotPreferences.libraryAnalyzeCaptures else {
            readQueue = []
            sortQueue = []
            unsortedExistingCount = 0
            updateCounts()
            return
        }
        let modelAvailable = CaptureLibraryAnalyzer.isModelAvailable
        let sortExisting = UpshotPreferences.librarySortExisting
        let autoSortSince = UpshotPreferences.libraryAutoSortSince
        var reads: [CaptureLibraryItem] = []
        var sorts: [CaptureLibraryItem] = []
        var unsortedExisting = 0
        for item in items where item != inFlight && !unreadable.contains(item.thumbnailKey) && !skippedRecordIDs.contains(item.id) {
            if deferredRequests[item.id] != nil { continue }
            if let deferred = deferredAnalyses[item.id]?.deferredAnalysis {
                if (deferred.automaticRecognitionState ?? deferred.historicalSearch?.state) == .pending { reads.append(item) }
                continue
            }
            let analysis = analyses[item.id] ?? unpublished[item.id]
            guard let analysis,
                  analysis.version == CaptureAnalysis.currentVersion,
                  analysis.fingerprint == item.thumbnailKey,
                  analysis.textRecognitionNeedsRetry != true,
                  analysis.textRecognitionNeedsRetry != nil || !analysis.lines.isEmpty else {
                let previousPath = analysis.flatMap { record in
                    record.fingerprint.lastIndex(of: ":").map { String(record.fingerprint[..<$0]) }
                }
                AppLog.event("library", "capture_library_read_scheduled", fields: [
                    "id": AppLog.identifier(item.id),
                    "analysis_present": String(analysis != nil),
                    "version_current": String(analysis?.version == CaptureAnalysis.currentVersion),
                    "fingerprint_matches": String(analysis?.fingerprint == item.thumbnailKey),
                    "source_matches": String(analysis?.fingerprint == item.thumbnailKey),
                    "retry": analysis?.textRecognitionNeedsRetry.map(String.init) ?? "unknown",
                    "path_matches": String(previousPath == item.fileURL.path)
                ])
                reads.append(item)
                continue
            }
            guard modelAvailable, analysis.classifier != .model, !analysis.modelDeclined else { continue }
            if sortExisting || item.createdAt >= autoSortSince {
                sorts.append(item)
            } else {
                unsortedExisting += 1
            }
        }
        readQueue = reads.sorted { $0.createdAt > $1.createdAt }
        sortQueue = sorts.sorted { $0.createdAt > $1.createdAt }
        unsortedExistingCount = unsortedExisting
        updateCounts()
        if pendingCount > 0, runner == nil { runner = Task { await drain() } }
    }

    func similar(to id: String, among candidates: [String], limit: Int) async -> [String] {
        guard analyses[id]?.hasFeaturePrint == true else { return [] }
        let withPrints = candidates.filter { $0 != id && analyses[$0]?.hasFeaturePrint == true }
        return await store.nearest(to: id, among: withPrints, limit: limit)
    }

    @discardableResult
    func analyzeDeferredCapture(_ id: String) async -> Bool {
        await ensureLoaded()
        if let request = deferredRequests[id] { return await request.value }
        guard deferredAnalyses[id] != nil else { return false }
        let request = Task {
            defer { deferredRequests[id] = nil }
            return await performDeferredCaptureRead(id)
        }
        deferredRequests[id] = request
        return await request.value
    }

    private func performDeferredCaptureRead(_ id: String) async -> Bool {
        if let record = deferredAnalyses[id] {
            let validated = await store.validateSources(current: [:], deferred: [id: record])
            if deferredAnalyses[id] == record { deferredAnalyses[id] = validated.deferred[id] }
        }
        guard let record = deferredAnalyses[id] else { return false }
        guard record.deferredAnalysis != nil,
              let separator = record.fingerprint.lastIndex(of: ":"),
              let owner = ScreenshotHistoryStore.shared.items.first(where: { $0.id.uuidString == id }),
              owner.url.standardizedFileURL == URL(fileURLWithPath: String(record.fingerprint[..<separator])).standardizedFileURL else {
            deferredAnalyses[id] = nil
            revision &+= 1
            CaptureSearchCoordinator.scheduleSync()
            CaptureLibraryModel.shared.refresh()
            return false
        }
        if latestItems == nil { await CaptureLibraryModel.shared.ensureItemsLoaded() }
        guard let item = latestItemsByID[id],
              let expectedIdentity = deferredAnalyses[id]?.deferredAnalysis?.identity else { return true }
        if deferredAnalyses[id]?.deferredAnalysis?.historicalSearch != nil || deferredAnalyses[id]?.deferredAnalysis?.automaticRecognitionState != nil {
            await updateHistoricalAttempt(id, state: .running)
            let deferred = deferredAnalyses[id]?.deferredAnalysis
            guard (deferred?.automaticRecognitionState ?? deferred?.historicalSearch?.state) == .running else { return true }
        }
        readingCaptureIDs.insert(id)
        defer { readingCaptureIDs.remove(id) }
        let work = Task.detached(priority: .userInitiated) {
            await CaptureLibraryAnalyzer.read(item, previous: nil)
        }
        guard let result = await work.value, result.analysis.textRecognitionNeedsRetry != true else {
            await updateHistoricalAttempt(id, state: .failed)
            return true
        }
        let matchesSource = await Task.detached(priority: .utility) {
            expectedIdentity.matchesSource(at: item.fileURL, pixelFingerprint: result.analysis.pixelFingerprint)
                && result.analysis.matchesSource(at: item.fileURL)
        }.value
        guard matchesSource,
              ScreenshotHistoryStore.shared.items.contains(where: {
                  $0.id.uuidString == id && $0.url.standardizedFileURL == item.fileURL.standardizedFileURL
                    && (deferredAnalyses[id]?.deferredAnalysis?.historicalSearch == nil || !$0.hasEdits)
              }),
              ScreenshotMetadataWriter.fingerprint(at: item.fileURL) == result.analysis.fingerprint else {
            deferredAnalyses[id] = nil
            revision &+= 1
            CaptureSearchCoordinator.scheduleSync()
            CaptureLibraryModel.shared.refresh()
            return true
        }
        var accepted = result.analysis
        accepted.historicalSearch = deferredAnalyses[id]?.deferredAnalysis?.historicalSearch
        accepted.historicalSearch?.state = .completed
        accepted.retireHistoricalFields(accepted.authoritativeSearchFields ?? [])
        guard await store.save(accepted, featurePrint: result.featurePrint) else {
            await updateHistoricalAttempt(id, state: .failed)
            return true
        }
        guard isCurrentlyLive(id) else {
            await store.remove(ids: [id])
            return true
        }
        deferredAnalyses[id] = nil
        analyses[id] = accepted
        revision &+= 1
        CaptureLibraryModel.shared.indexDidChange(changed: [id])
        CaptureSearchCoordinator.scheduleSync()
        if result.analysis.classifier != .model, !result.analysis.modelDeclined,
           CaptureLibraryAnalyzer.isModelAvailable, isDueForSorting(item) {
            sortQueue.append(item)
            updateCounts()
            if runner == nil { runner = Task { await drain() } }
        }
        return true
    }

    private func updateHistoricalAttempt(_ id: String, state: CaptureHistoricalSearch.State) async {
        guard var record = deferredAnalyses[id],
              record.deferredAnalysis?.historicalSearch != nil || record.deferredAnalysis?.automaticRecognitionState != nil else { return }
        record.deferredAnalysis?.historicalSearch?.state = state
        if record.deferredAnalysis?.automaticRecognitionState != nil { record.deferredAnalysis?.automaticRecognitionState = state }
        if !(await store.save(record, featurePrint: nil)) {
            record.deferredAnalysis?.historicalSearch?.state = .failed
            if record.deferredAnalysis?.automaticRecognitionState != nil { record.deferredAnalysis?.automaticRecognitionState = .failed }
        }
        deferredAnalyses[id] = record
        revision &+= 1
        CaptureLibraryModel.shared.indexDidChange(changed: [id])
        if let state = record.deferredAnalysis?.historicalSearch?.state {
            _ = await CaptureSearchDatabase.shared.updateHistoricalState(id: id, state: state)
        }
    }

    private func drain() async {
        defer { runner = nil }
        while UpshotPreferences.libraryAnalyzeCaptures {
            if shouldPause {
                try? await Task.sleep(for: .seconds(10))
                continue
            }

            let isReading = !readQueue.isEmpty
            guard let item = isReading ? readQueue.first : sortQueue.first else { break }
            if isReading { readQueue.removeFirst() } else { sortQueue.removeFirst() }
            inFlight = item
            defer { inFlight = nil }
            if deferredAnalyses[item.id]?.deferredAnalysis?.historicalSearch != nil || deferredAnalyses[item.id]?.deferredAnalysis?.automaticRecognitionState != nil {
                let deferred = deferredAnalyses[item.id]?.deferredAnalysis
                guard (deferred?.automaticRecognitionState ?? deferred?.historicalSearch?.state) == .pending else { continue }
                await analyzeDeferredCapture(item.id)
                updateCounts()
                continue
            }
            let previous = analyses[item.id] ?? unpublished[item.id]
            if isReading, let previous, previous.matchesSource(at: item.fileURL), previous.textRecognitionNeedsRetry == false { continue }
            if !isReading, let previous, !previous.matchesSource(at: item.fileURL) {
                analyses[item.id] = nil
                unpublished[item.id] = nil
                CaptureLibraryModel.shared.refresh()
                continue
            }
            if isReading { readingCaptureIDs.insert(item.id) }
            defer { if isReading { readingCaptureIDs.remove(item.id) } }
            let work = Task.detached(priority: .background) { () -> CaptureLibraryAnalyzer.Result? in
                if !isReading, let previous {
                    return .init(analysis: await CaptureLibraryAnalyzer.sort(previous, item: item), featurePrint: nil)
                }
                return await CaptureLibraryAnalyzer.read(item, previous: previous)
            }
            if let result = await work.value {
                var accepted = result.analysis
                guard accepted.matchesSource(at: item.fileURL) else { continue }
                if !item.isVideo, accepted.sourceIdentity == nil {
                    accepted.sourceIdentity = ScreenshotFileIdentity.read(item.fileURL)
                    let fileURL = item.fileURL
                    accepted.pixelFingerprint = await Task.detached(priority: .utility) { CaptureImageFingerprint.pixels(at: fileURL) }.value
                }
                guard isCurrentlyLive(item.id) else { continue }
                guard await store.save(accepted, featurePrint: result.featurePrint) else { continue }
                guard isCurrentlyLive(item.id) else {
                    await store.remove(ids: [item.id])
                    continue
                }
                if !item.isVideo, accepted.sourceIdentity.map({ auditedIdentities[item.id]?.hasSameContentAttributes(as: $0) }) != true {
                    let payload = CaptureFileMetadataPayload(
                        captureID: item.id,
                        title: result.analysis.title ?? item.source?.windowTitle ?? item.name,
                        ocrText: result.analysis.text,
                        category: result.analysis.category?.rawValue,
                        keywords: result.analysis.keywords,
                        source: item.source,
                        expectedFingerprint: accepted.fingerprint,
                        expectedIdentity: accepted.sourceIdentity
                    )
                    let fileURL = item.fileURL
                    let identity = await Task.detached(priority: .utility) {
                        ScreenshotMetadataWriter.write(payload, to: fileURL)
                    }.value
                    if let identity { accepted.sourceIdentity = identity }
                    guard isCurrentlyLive(item.id), accepted.matchesSource(at: fileURL) else {
                        if !isCurrentlyLive(item.id) { await store.remove(ids: [item.id]) }
                        continue
                    }
                    _ = await store.save(accepted, featurePrint: nil)
                }
                guard isCurrentlyLive(item.id) else {
                    await store.remove(ids: [item.id])
                    continue
                }
                unpublished[item.id] = accepted
                schedulePublish()

                if isReading, result.analysis.classifier != .model, !result.analysis.modelDeclined, CaptureLibraryAnalyzer.isModelAvailable {
                    if isDueForSorting(item) { sortQueue.append(item) } else { unsortedExistingCount += 1 }
                }
            } else {
                unreadable.insert(item.thumbnailKey)
            }
            updateCounts()
        }
        publish()
    }

    private func isDueForSorting(_ item: CaptureLibraryItem) -> Bool {
        UpshotPreferences.librarySortExisting || item.createdAt >= UpshotPreferences.libraryAutoSortSince
    }

    private func updateCounts() {
        if readingCount != readQueue.count { readingCount = readQueue.count }
        if sortingCount != sortQueue.count { sortingCount = sortQueue.count }
    }

    private var shouldPause: Bool {
        ScreenRecordingManager.shared.isActive
            || ProcessInfo.processInfo.isLowPowerModeEnabled
            || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    }

    private func schedulePublish() {
        guard publishTask == nil else { return }
        publishTask = Task {
            try? await Task.sleep(for: .milliseconds(800))
            publish()
        }
    }

    private func publish() {
        publishTask?.cancel()
        publishTask = nil
        guard !unpublished.isEmpty else { return }
        var validated: [String: CaptureAnalysis] = [:]
        var droppedDeleted: [String] = []
        for (id, analysis) in unpublished {
            if removedIDs.contains(id) {
                droppedDeleted.append(id)
                continue
            }
            if let current = latestItemsByID[id] {
                if current.isVideo || current.thumbnailKey == analysis.fingerprint {
                    validated[id] = analysis
                }
            } else if latestItems == nil {
                validated[id] = analysis
            } else {
                droppedDeleted.append(id)
            }
        }
        unpublished = [:]
        if !droppedDeleted.isEmpty {
            Task { await store.remove(ids: droppedDeleted) }
        }
        guard !validated.isEmpty else { return }
        let changed = Set(validated.keys)
        analyses.merge(validated) { _, new in new }
        revision &+= 1
        CaptureLibraryModel.shared.indexDidChange(changed: changed)
        CaptureSearchCoordinator.scheduleSync()
    }

    private func observeHistory() {
        withObservationTracking {
            _ = ScreenshotHistoryStore.shared.items
            _ = RecordingProjectStore.shared.projects
        } onChange: {
            Task { @MainActor in
                CaptureLibraryModel.shared.refresh()
                CaptureLibraryIndex.shared.observeHistory()
            }
        }
    }
}

actor CaptureLibraryIndexStore {
    private let directory: URL
    private let repairHistoryURL: URL
    private let repairHistoryDirectory: URL
    private let repairLogsDirectory: URL
    private var pack: CaptureFeaturePrintPack

    private var unpackable: Set<CaptureFeaturePrintPack.Key> = []

    init(directory: URL, historyURL: URL? = nil, historyDirectory: URL? = nil, logsDirectory: URL? = nil) {
        self.directory = directory
        pack = CaptureFeaturePrintPack(url: directory.appendingPathComponent("Feature Prints.pack"))
        let support = directory.deletingLastPathComponent()
        repairHistoryURL = historyURL ?? support.appendingPathComponent("history.json")
        repairHistoryDirectory = historyDirectory ?? support.appendingPathComponent("History")
        repairLogsDirectory = logsDirectory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Upshot")
    }

    private(set) var skippedRecordIDs: Set<String> = []

    func loadAll() throws -> (current: [String: CaptureAnalysis], deferred: [String: CaptureAnalysis], cohort: [String: ScreenshotFileIdentity]) {
        let manager = FileManager.default
        skippedRecordIDs = []
        guard manager.fileExists(atPath: directory.path) else { return ([:], [:], [:]) }
        let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.range(of: #"^[a-f0-9]{32}\.json$"#, options: .regularExpression) != nil }
        if files.isEmpty, !manager.fileExists(atPath: repairHistoryURL.path) { return ([:], [:], [:]) }
        _ = try JSONDecoder().decode([CaptureAnalysisRepair.HistoryEntry].self, from: Data(contentsOf: repairHistoryURL))
        let repair = CaptureAnalysisRepair(historyURL: repairHistoryURL, historyDirectory: repairHistoryDirectory, logsDirectory: repairLogsDirectory)
        let priorRows: [String: CaptureHistoricalSearchMigration.PriorSearchRow]
        do { priorRows = try CaptureHistoricalSearchMigration.previousRows(directory: directory) }
        catch {
            priorRows = [:]
            AppLog.event("library", "capture_library_prior_search_unreadable", fields: ["error": AppLog.error(error)])
        }
        let cohort: CaptureHistoricalSearchCohort?
        do { cohort = try CaptureHistoricalSearchMigration.cohort(in: directory) }
        catch {
            cohort = nil
            AppLog.event("library", "capture_library_migration_cohort_unreadable", fields: ["error": AppLog.error(error)])
        }
        let previousText = (try? CaptureHistoricalSearchMigration.previousSearchText(directory: directory,
            historyDirectory: repairHistoryDirectory, history: repair.history, cohortOverride: cohort)) ?? [:]
        let owners = Dictionary(repair.history.keys.map { (url($0, "json").lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
        let decoder = JSONDecoder()
        var result: [String: CaptureAnalysis] = [:]
        var deferred: [String: CaptureAnalysis] = [:]
        var inferredCount = 0
        var recognitionCount = 0
        var prunedOrphanCount = 0
        var recognizedIDs: Set<String> = []
        for file in files {
            var recordID = owners[file.lastPathComponent]
            do {
                let analysis = try decoder.decode(CaptureAnalysis.self, from: Data(contentsOf: file))
                recordID = analysis.id
                guard file.lastPathComponent == url(analysis.id, "json").lastPathComponent else {
                    throw CaptureHistoricalSearchMigration.Failure.incompleteImport
                }
                if !analysis.id.hasPrefix("recording:"), repair.history[analysis.id] == nil {
                    if Self.isTrashedOrphan(analysis, priorRows: priorRows, cohort: cohort, fileManager: manager) {
                        remove(ids: [analysis.id])
                        prunedOrphanCount += 1
                        AppLog.event("library", "capture_library_orphan_pruned", fields: [
                            "record": AppLog.identifier(analysis.id)
                        ])
                        continue
                    }
                    throw CaptureHistoricalSearchMigration.Failure.incompleteImport
                }
                let attributes = try manager.attributesOfItem(atPath: file.path)
                guard let savedAt = attributes[.modificationDate] as? Date else { throw CaptureHistoricalSearchMigration.Failure.incompleteImport }
                switch repair.resolve(analysis, savedAt: savedAt) {
                case .valid(let current):
                    let normalized = addingCurrentSourceBaseline(current)
                    if normalized != analysis, !save(normalized, featurePrint: nil) { throw CaptureHistoricalSearchMigration.Failure.incompleteImport }
                    result[current.id] = normalized
                case .inferred(let repaired):
                    let normalized = addingCurrentSourceBaseline(repaired)
                    guard save(normalized, featurePrint: nil) else { throw CaptureHistoricalSearchMigration.Failure.incompleteImport }
                    result[repaired.id] = normalized
                    inferredCount += 1
                case .deferred(var record):
                    if record.deferredAnalysis?.historicalSearch != nil || record.deferredAnalysis?.automaticRecognitionState != nil {
                        guard cohort?.identities[record.id] != nil else { throw CaptureHistoricalSearchMigration.Failure.incompleteImport }
                    }
                    if record.deferredAnalysis?.historicalSearch == nil, let prior = priorRows[record.id],
                       !prior.fields.isEmpty, prior.id == record.id, !prior.hasEdits,
                       let row = repair.history[record.id], row.hasEdits != true,
                       URL(fileURLWithPath: prior.path).standardizedFileURL == repairHistoryDirectory.appendingPathComponent(row.fileName).standardizedFileURL {
                        guard previousText[record.id] != nil else { throw CaptureHistoricalSearchMigration.Failure.incompleteImport }
                    }
                    if record.deferredAnalysis?.historicalSearch == nil,
                       let (identity, text, state) = previousText[record.id],
                       record.deferredAnalysis?.identity.hasSameContentAttributes(as: identity) == true {
                        var libraryFields: [String: String] = ["ocr_text": analysis.text, "keywords": analysis.keywords.joined(separator: "\n")]
                        libraryFields["category"] = analysis.category?.title
                        libraryFields["ai_title"] = analysis.title
                        record.deferredAnalysis?.identity = identity
                        record.deferredAnalysis?.historicalSearch = CaptureHistoricalSearch(text: text, state: state, observedIdentity: identity,
                            indexedFields: priorRows[record.id]?.fields, libraryFields: libraryFields)
                    }
                    if record.deferredAnalysis?.historicalSearch?.state == .running { record.deferredAnalysis?.historicalSearch?.state = .failed }
                    if record.deferredAnalysis?.automaticRecognitionState == .running { record.deferredAnalysis?.automaticRecognitionState = .failed }
                    record = addingCurrentSourceBaseline(record)
                    if record != analysis, !save(record, featurePrint: nil) { throw CaptureHistoricalSearchMigration.Failure.incompleteImport }
                    deferred[record.id] = record
                case .needsRecognition(let reason):
                    recognitionCount += 1
                    recognizedIDs.insert(analysis.id)
                    if let expected = cohort?.identities[analysis.id], let row = repair.history[analysis.id],
                       let identity = ScreenshotFileIdentity.read(repairHistoryDirectory.appendingPathComponent(row.fileName)),
                       expected.hasSameContentAttributes(as: identity) {
                        var record = analysis
                        record.deferredAnalysis = CaptureDeferredAnalysis(identity: identity, originalIndexSaveTime: savedAt,
                            reason: reason, automaticRecognitionState: .pending)
                        record = addingCurrentSourceBaseline(record)
                        guard save(record, featurePrint: nil) else { throw CaptureHistoricalSearchMigration.Failure.incompleteImport }
                        deferred[record.id] = record
                    }
                }
            } catch {
                if let recordID { skippedRecordIDs.insert(recordID) }
                AppLog.event("library", "capture_library_index_entry_skipped", fields: [
                    "record": recordID.map(AppLog.identifier) ?? file.deletingPathExtension().lastPathComponent,
                    "error": AppLog.error(error)
                ])
            }
        }
        for (id, prior) in priorRows where prior.requiresAnalysis && manager.fileExists(atPath: prior.path) {
            guard result[id] == nil, deferred[id] == nil, !recognizedIDs.contains(id), !skippedRecordIDs.contains(id) else { continue }
            skippedRecordIDs.insert(id)
            AppLog.event("library", "capture_library_index_entry_skipped", fields: ["record": AppLog.identifier(id), "reason": "missing_analysis_or_history_entry"])
        }
        AppLog.event("library", "capture_library_index_reconciled", fields: [
            "current": String(result.count), "inferred_metadata_only": String(inferredCount),
            "deferred": String(deferred.count), "targeted_recognition": String(recognitionCount),
            "pruned_orphans": String(prunedOrphanCount), "skipped": String(skippedRecordIDs.count)
        ])
        return (result, deferred, cohort?.identities ?? [:])
    }

    private static func isTrashedOrphan(
        _ analysis: CaptureAnalysis,
        priorRows: [String: CaptureHistoricalSearchMigration.PriorSearchRow],
        cohort: CaptureHistoricalSearchCohort?,
        fileManager: FileManager
    ) -> Bool {
        guard cohort?.identities[analysis.id] == nil,
              let separator = analysis.fingerprint.lastIndex(of: ":") else {
            return false
        }
        if let prior = priorRows[analysis.id], fileManager.fileExists(atPath: prior.path) {
            return false
        }
        let sourcePath = String(analysis.fingerprint[..<separator])
        guard !sourcePath.isEmpty else { return false }
        return !fileManager.fileExists(atPath: sourcePath)
    }

    func validateSources(current: [String: CaptureAnalysis], deferred: [String: CaptureAnalysis]) -> (current: [String: CaptureAnalysis], deferred: [String: CaptureAnalysis]) {
        func validated(_ records: [String: CaptureAnalysis]) -> [String: CaptureAnalysis] {
            var result: [String: CaptureAnalysis] = [:]
            for (id, record) in records {
                guard let separator = record.fingerprint.lastIndex(of: ":") else { continue }
                let source = URL(fileURLWithPath: String(record.fingerprint[..<separator]))
                if id.hasPrefix("recording:") { result[id] = record; continue }
                if let deferred = record.deferredAnalysis {
                    guard deferred.identity.matchesSource(at: source, pixelFingerprint: record.pixelFingerprint) else { continue }
                } else if !record.matchesSource(at: source) { continue }
                let updated = addingCurrentSourceBaseline(record)
                if updated != record, !save(updated, featurePrint: nil) { continue }
                result[id] = updated
            }
            return result
        }
        return (validated(current), validated(deferred))
    }

    private func addingCurrentSourceBaseline(_ analysis: CaptureAnalysis) -> CaptureAnalysis {
        guard !analysis.id.hasPrefix("recording:"), let separator = analysis.fingerprint.lastIndex(of: ":") else { return analysis }
        let source = URL(fileURLWithPath: String(analysis.fingerprint[..<separator]))
        guard let identity = ScreenshotFileIdentity.read(source) else { return analysis }
        var updated = analysis
        if updated.pixelFingerprint == nil { updated.pixelFingerprint = CaptureImageFingerprint.pixels(at: source) }
        if updated.deferredAnalysis != nil {
            updated.deferredAnalysis?.identity = identity
            updated.deferredAnalysis?.historicalSearch?.observedIdentity = identity
            updated.deferredAnalysis?.historicalSearch?.pixelFingerprint = updated.pixelFingerprint
        } else { updated.sourceIdentity = identity }
        updated.historicalSearch?.observedIdentity = identity
        updated.historicalSearch?.pixelFingerprint = updated.pixelFingerprint
        return updated
    }

    @discardableResult
    func save(_ analysis: CaptureAnalysis, featurePrint: Data?) -> Bool {
        do {
            let source = analysis.fingerprint.lastIndex(of: ":").map { URL(fileURLWithPath: String(analysis.fingerprint[..<$0])) }
            let validatesIdentity = analysis.sourceIdentity != nil || analysis.metadataRepair != nil
            if analysis.deferredAnalysis == nil, validatesIdentity, let source, !analysis.matchesSource(at: source) { return false }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if let featurePrint {
                try featurePrint.write(to: url(analysis.id, "print"), options: .atomic)

                let key = CaptureFeaturePrintPack.key(analysis.id)
                unpackable.remove(key)
                if let elements = Self.elements(ofArchive: featurePrint) {
                    pack.open()
                    pack.append([(key, elements)])
                }
            }
            try JSONEncoder().encode(analysis).write(to: url(analysis.id, "json"), options: .atomic)
            return analysis.deferredAnalysis != nil || !validatesIdentity || source.map { analysis.matchesSource(at: $0) } != false
        } catch {
            AppLog.event("library", "failed_to_save_library_index_entry", fields: ["error": AppLog.error(error)])
            return false
        }
    }

    func forgetFeaturePrints() {
        pack.close()
    }

    func remove(ids: [String]) {
        for id in ids {
            try? FileManager.default.removeItem(at: url(id, "json"))
            try? FileManager.default.removeItem(at: url(id, "print"))
        }
    }

    func nearest(to id: String, among candidates: [String], limit: Int) -> [String] {
        pack.open()
        let target = CaptureFeaturePrintPack.key(id)
        let keyed = candidates.map { ($0, CaptureFeaturePrintPack.key($0)) }

        var missing: [(CaptureFeaturePrintPack.Key, [Float])] = []
        for (candidate, key) in [(id, target)] + keyed where !pack.contains(key) && !unpackable.contains(key) {
            if let data = try? Data(contentsOf: url(candidate, "print")),
               let elements = Self.elements(ofArchive: data) {
                missing.append((key, elements))
            } else {
                unpackable.insert(key)
            }
        }
        pack.append(missing)
        return pack.nearest(to: target, among: keyed, limit: limit)
    }

    private static func elements(ofArchive data: Data) -> [Float]? {
        guard let observation = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data),
              observation.elementType == .float else { return nil }
        return observation.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    private func url(_ id: String, _ pathExtension: String) -> URL {
        let digest = SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest).appendingPathExtension(pathExtension)
    }
}

nonisolated struct CaptureFeaturePrintPack {
    struct Key: Hashable {
        var high: UInt64
        var low: UInt64
    }

    private static let magic: UInt32 = 0x5046_4453
    private static let headerSize = 8
    private static let keySize = 16

    let url: URL
    private var data: Data?
    private var dimension = 0

    private var offsets: [Key: Int] = [:]
    private var recordCount = 0
    private var isOpen = false

    init(url: URL) {
        self.url = url
    }

    static func key(_ id: String) -> Key {
        SHA256.hash(data: Data(id.utf8)).withUnsafeBytes {
            Key(high: $0.loadUnaligned(as: UInt64.self), low: $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
        }
    }

    private var recordSize: Int { Self.keySize + dimension * MemoryLayout<Float>.size }

    func contains(_ key: Key) -> Bool { offsets[key] != nil }

    mutating func open() {
        guard !isOpen else { return }
        isOpen = true
        guard let mapped = try? Data(contentsOf: url, options: .alwaysMapped),
              mapped.count >= Self.headerSize else { return }
        let (magic, dimension) = mapped.withUnsafeBytes {
            ($0.loadUnaligned(as: UInt32.self), Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)))
        }
        guard magic == Self.magic, dimension > 0 else { return }
        self.dimension = dimension
        let size = recordSize
        mapped.withUnsafeBytes { bytes in
            var offset = Self.headerSize
            while offset + size <= bytes.count {
                let key = Key(high: bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self),
                              low: bytes.loadUnaligned(fromByteOffset: offset + 8, as: UInt64.self))
                offsets[key] = offset + Self.keySize
                offset += size
                recordCount += 1
            }
        }
        data = mapped
        if recordCount > offsets.count * 2 + 256 { compact() }
    }

    mutating func close() {
        data = nil
        dimension = 0
        offsets = [:]
        recordCount = 0
        isOpen = false
    }

    mutating func append(_ entries: [(Key, [Float])]) {
        if dimension == 0, let first = entries.first { dimension = first.1.count }
        let entries = entries.filter { $0.1.count == dimension }
        guard !entries.isEmpty else { return }
        var bytes = Data()
        bytes.reserveCapacity((data == nil ? Self.headerSize : 0) + entries.count * recordSize)
        if data == nil {
            withUnsafeBytes(of: Self.magic) { bytes.append(contentsOf: $0) }
            withUnsafeBytes(of: UInt32(dimension)) { bytes.append(contentsOf: $0) }
        }
        for (key, elements) in entries {
            withUnsafeBytes(of: key.high) { bytes.append(contentsOf: $0) }
            withUnsafeBytes(of: key.low) { bytes.append(contentsOf: $0) }
            elements.withUnsafeBytes { bytes.append(contentsOf: $0) }
        }
        do {
            if data == nil {
                try bytes.write(to: url, options: .atomic)
            } else {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: bytes)
            }
        } catch {

            try? FileManager.default.removeItem(at: url)
        }
        close()
        open()
    }

    func nearest(to targetKey: Key, among candidates: [(id: String, key: Key)], limit: Int) -> [String] {
        guard let data, let targetOffset = offsets[targetKey] else { return [] }
        let dimension = dimension
        return data.withUnsafeBytes { bytes -> [String] in
            func elements(at offset: Int) -> UnsafePointer<Float> {
                UnsafePointer((bytes.baseAddress! + offset).assumingMemoryBound(to: Float.self))
            }
            let target = elements(at: targetOffset)
            var scored: [(id: String, distance: Float)] = []
            scored.reserveCapacity(candidates.count)
            for candidate in candidates where candidate.key != targetKey {
                guard let offset = offsets[candidate.key] else { continue }
                var distance: Float = 0
                vDSP_distancesq(target, 1, elements(at: offset), 1, &distance, vDSP_Length(dimension))
                scored.append((candidate.id, distance))
            }
            return scored.sorted { $0.distance < $1.distance }.prefix(limit).map(\.id)
        }
    }

    private mutating func compact() {
        guard let data else { return }
        var bytes = Data(data.prefix(Self.headerSize))
        bytes.reserveCapacity(Self.headerSize + offsets.count * recordSize)
        for offset in offsets.values {
            bytes.append(data[(offset - Self.keySize)..<(offset + recordSize - Self.keySize)])
        }
        try? bytes.write(to: url, options: .atomic)
        close()
        open()
    }
}

extension CaptureLibraryIndex {
    func installRenderAnalyses(_ fixtureAnalyses: [String: CaptureAnalysis], unsortedExistingCount fixtureUnsortedExistingCount: Int, readingCount fixtureReadingCount: Int, deferredAnalyses fixtureDeferredAnalyses: [String: CaptureAnalysis] = [:]) {
        precondition(UpshotStorage.isRenderingStates)
        analyses = fixtureAnalyses
        deferredAnalyses = fixtureDeferredAnalyses
        unpublished = [:]
        removedIDs = []
        readingCaptureIDs = Set(fixtureDeferredAnalyses.compactMap { id, analysis in
            let deferred = analysis.deferredAnalysis
            return (deferred?.automaticRecognitionState ?? deferred?.historicalSearch?.state) == .running ? id : nil
        })
        latestItems = nil
        latestItemsByID = [:]
        unsortedExistingCount = fixtureUnsortedExistingCount
        readingCount = fixtureReadingCount
        sortingCount = 0
        isLoaded = true
        revision &+= 1
        CaptureLibraryModel.shared.indexDidChange(changed: Set(fixtureAnalyses.keys).union(fixtureDeferredAnalyses.keys))
    }
}
