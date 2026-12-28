import Foundation
import SQLite3

private nonisolated let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

nonisolated struct CaptureSearchRecord: Sendable {
    var id: String
    var libraryID: String
    var kind: String
    var name: String
    var fileName: String
    var path: String
    var createdAt: Date
    var updatedAt: Date
    var width: Int
    var height: Int
    var duration: Double?
    var appName: String?
    var bundleIdentifier: String?
    var windowTitle: String?
    var url: String?
    var domain: String?
    var documentPath: String?
    var repoName: String?
    var repoRoot: String?
    var gitBranch: String?
    var category: String?
    var aiTitle: String?
    var keywords: [String]
    var ocrText: String?
    var transcript: String?
    var cloudURL: String?
    var hasEdits: Bool
    var recordingID: String?
    var packagePath: String?
    var platform: String?
    var interfaceKind: String?
    var visualDescription: String?
    var appearance: String?
    var colors: [CaptureColor] = []
    var imageLabels: [String] = []
    var historicalSearchText: String?
    var historicalSearchState: String?
    var historicalSearchFields: [String: String]?
    var validationIdentity: ScreenshotFileIdentity?
    var validationPixelFingerprint: String?

    func addingHistoricalSearch(_ historical: CaptureHistoricalSearch?) -> Self {
        var record = self
        record.historicalSearchText = historical?.text
        record.historicalSearchState = historical?.provenance
        record.historicalSearchFields = historical?.fields
        if let historical {
            record.validationIdentity = historical.observedIdentity
            record.validationPixelFingerprint = historical.pixelFingerprint
        }
        return record
    }

    func replacingAnalysis(with analysis: CaptureAnalysis?) -> CaptureSearchRecord {
        var record = self
        record.category = analysis?.category?.rawValue
        record.aiTitle = analysis?.title
        record.keywords = analysis?.keywords ?? []
        record.ocrText = analysis?.text.isEmpty == false ? analysis?.text : nil
        record.transcript = analysis?.transcript
        record.platform = analysis?.platform?.rawValue
        record.interfaceKind = analysis?.interfaceKind?.rawValue
        record.visualDescription = analysis?.visualDescription
        record.appearance = analysis?.appearance?.rawValue
        record.colors = analysis?.colors ?? []
        record.imageLabels = analysis?.imageLabels ?? []
        record.validationIdentity = analysis?.sourceIdentity ?? analysis?.metadataRepair?.inferredIdentity
        record.validationPixelFingerprint = analysis?.pixelFingerprint
        return record
    }

    var visualSearchText: (platform: String, interfaceKind: String, appearance: String, colors: String, imageLabels: String) {
        let platformWords: String = switch platform.flatMap(CapturePlatform.init(rawValue:)) {
        case .macos: "macos mac"
        case .ios: "ios iphone"
        case .ipados: "ipados ipad"
        case .android: "android"
        case .web: "web"
        case .terminal: "terminal"
        case .some(.none), nil: ""
        }
        let interfaceWords = interfaceKind.flatMap(CaptureInterfaceKind.init(rawValue:)) == .notInterface
            ? "" : (interfaceKind ?? "").replacingOccurrences(of: "_", with: " ")
        var seen = Set<String>()
        let colorNames = colors.map(\.name).filter { seen.insert($0).inserted }.joined(separator: " ")
        return (platformWords, interfaceWords, appearance ?? "", colorNames, imageLabels.joined(separator: ", "))
    }
}

nonisolated enum CaptureSearchSort: String, CaseIterable, Sendable {
    case relevance, newest, oldest
}

nonisolated struct CaptureSearchQuery: Sendable {
    var query: String?
    var kind: String?
    var app: String?
    var domain: String?
    var repo: String?
    var branch: String?
    var category: String?
    var since: Date?
    var until: Date?
    var hasURL: Bool?
    var platforms: [String] = []
    var interfaceKinds: [String] = []
    var appearances: [String] = []
    var colors: [String] = []
    var minimumColorShare: Double?
    var sort: CaptureSearchSort = .relevance
    var offset: Int = 0
    var limit: Int = 20

    static let maximumLimit = 200
    static let maximumOffset = 100_000
}

nonisolated struct CaptureSearchPage: Sendable {
    var hits: [CaptureSearchHit]
    var total: Int
    var offset: Int
    var nextOffset: Int?
    var sort: CaptureSearchSort

    static func empty(sort: CaptureSearchSort) -> CaptureSearchPage {
        CaptureSearchPage(hits: [], total: 0, offset: 0, nextOffset: nil, sort: sort)
    }
}

nonisolated struct CaptureSearchHit: Sendable {
    var record: CaptureSearchRecord
    var score: Double?
    var snippet: String?
    var wordMatch: CaptureSearchDatabase.WordMatch?

    func jsonValue(includeOCR: Bool = false) -> JSONValue {
        let iso = ISO8601DateFormatter()
        var obj: [String: JSONValue] = [
            "id": .string(record.id),
            "libraryId": .string(record.libraryID),
            "kind": .string(record.kind),
            "name": .string(record.name),
            "fileName": .string(record.fileName),
            "path": .string(record.path),
            "width": .number(Double(record.width)),
            "height": .number(Double(record.height)),
            "createdAt": .string(iso.string(from: record.createdAt)),
            "updatedAt": .string(iso.string(from: record.updatedAt)),
            "hasEdits": .bool(record.hasEdits),
        ]
        if let duration = record.duration {
            obj["durationSeconds"] = .number((duration * 100).rounded() / 100)
        }
        if let cloudURL = record.cloudURL { obj["cloudURL"] = .string(cloudURL) }
        if let recordingID = record.recordingID { obj["recordingId"] = .string(recordingID) }
        if let packagePath = record.packagePath { obj["packagePath"] = .string(packagePath) }
        if let category = record.category { obj["category"] = .string(category) }
        if let aiTitle = record.aiTitle { obj["aiTitle"] = .string(aiTitle) }
        if !record.keywords.isEmpty { obj["keywords"] = .array(record.keywords.map { .string($0) }) }
        if let platform = record.platform { obj["platform"] = .string(platform) }
        if let interfaceKind = record.interfaceKind { obj["interfaceKind"] = .string(interfaceKind) }
        if let visualDescription = record.visualDescription { obj["visualDescription"] = .string(visualDescription) }
        if let appearance = record.appearance { obj["appearance"] = .string(appearance) }
        if !record.colors.isEmpty {
            obj["colors"] = .array(record.colors.map { color in
                .object(["hex": .string(color.hex), "name": .string(color.name), "share": .number(color.share)])
            })
        }
        if !record.imageLabels.isEmpty { obj["imageLabels"] = .array(record.imageLabels.map { .string($0) }) }

        var source: [String: JSONValue] = [:]
        if let v = record.appName, !v.isEmpty { source["appName"] = .string(v) }
        if let v = record.bundleIdentifier, !v.isEmpty { source["bundleIdentifier"] = .string(v) }
        if let v = record.windowTitle, !v.isEmpty { source["windowTitle"] = .string(v) }
        if let v = record.url, !v.isEmpty { source["url"] = .string(v) }
        if let v = record.domain, !v.isEmpty { source["domain"] = .string(v) }
        if let v = record.documentPath, !v.isEmpty { source["documentPath"] = .string(v) }
        if let v = record.repoName, !v.isEmpty { source["repoName"] = .string(v) }
        if let v = record.repoRoot, !v.isEmpty { source["repoRoot"] = .string(v) }
        if let v = record.gitBranch, !v.isEmpty { source["gitBranch"] = .string(v) }
        if !source.isEmpty { obj["source"] = .object(source) }

        if let state = record.historicalSearchState {
            obj["historicalSearchProvenance"] = .string(state)
            obj["historicalSearchFields"] = .array((record.historicalSearchFields?.keys.sorted() ?? ["ocr_text"]).map { .string($0) })
        }
        if record.historicalSearchState == nil, let snippet, !snippet.isEmpty { obj["snippet"] = .string(snippet) }
        if let score { obj["bm25Score"] = .number((score * 1000).rounded() / 1000) }
        if let wordMatch { obj["queryMatch"] = .string(wordMatch.resultValue) }
        if includeOCR, let ocr = record.ocrText, !ocr.isEmpty { obj["ocrText"] = .string(ocr) }
        if includeOCR, let transcript = record.transcript, !transcript.isEmpty { obj["transcript"] = .string(transcript) }
        return .object(obj)
    }
}

actor CaptureSearchDatabase {
    enum Failure: LocalizedError {
        case unavailable
        var errorDescription: String? { "Library search is temporarily unavailable. Retry to rebuild it from saved analysis." }
    }

    private var currentViewReady = false
    private var queryFailed = false
    private var validatedFiles: [String: ScreenshotFileIdentity] = [:]
    private var validatedPixels: [String: String] = [:]

    private var filesUnchanged: Bool {
        for (path, expected) in validatedFiles {
            let url = URL(fileURLWithPath: path)
            guard expected.matchesSource(at: url, pixelFingerprint: validatedPixels[path]),
                  let current = ScreenshotFileIdentity.read(url) else { return false }
            if current != expected { validatedFiles[path] = current }
        }
        return true
    }
    func updateHistoricalState(id: String, state: CaptureHistoricalSearch.State) -> Bool {
        var succeeded = false
        defer { if !succeeded { currentViewReady = false } }
        guard ensureOpen() else { return false }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "UPDATE captures SET historical_search_state = ? WHERE library_id = ? AND historical_search_state IS NOT NULL", -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        bindText(statement, 1, state == .failed ? "unverified_failed" : "unverified_pending")
        bindText(statement, 2, id)
        succeeded = sqlite3_step(statement) == SQLITE_DONE
        return succeeded
    }
    static let shared = CaptureSearchDatabase(
        url: UpshotStorage.applicationSupportDirectory
            .appendingPathComponent("Library Index", isDirectory: true)
            .appendingPathComponent("search.sqlite")
    )

    private let url: URL
    private var db: OpaquePointer?

    init(url: URL) {
        self.url = url
    }

    isolated deinit {
        if let db { sqlite3_close(db) }
    }

    @discardableResult
    func sync(records: [CaptureSearchRecord]) -> Bool {
        currentViewReady = false
        guard ensureOpen(), exec("BEGIN IMMEDIATE;") else { return false }
        var committed = false
        defer { if !committed { exec("ROLLBACK;") } }
        guard exec("DELETE FROM captures;"), exec("DELETE FROM captures_fts;") else { return false }

        let insertSQL = """
        INSERT OR REPLACE INTO captures (
            id, library_id, kind, name, file_name, path, created_at, updated_at,
            width, height, duration, app_name, bundle_id, window_title,
            url, domain, document_path, repo_name, repo_root, git_branch,
            category, ai_title, keywords, ocr_text, transcript,
            cloud_url, has_edits, recording_id, package_path,
            platform, interface_kind, visual_description, appearance, colors, image_labels,
            historical_search_text, historical_search_state, historical_search_fields
        ) VALUES (
            ?, ?, ?, ?, ?, ?, ?, ?,
            ?, ?, ?, ?, ?, ?,
            ?, ?, ?, ?, ?, ?,
            ?, ?, ?, ?, ?,
            ?, ?, ?, ?,
            ?, ?, ?, ?, ?, ?, ?, ?, ?
        );
        """
        let ftsSQL = """
        INSERT INTO captures_fts (
            capture_id, name, app_name, window_title, url, domain,
            repo_name, git_branch, document_path, category, ai_title,
            keywords, ocr_text, transcript,
            visual_description, platform, interface_kind, appearance, colors, image_labels
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """

        var insertStmt: OpaquePointer?
        var ftsStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, insertSQL, -1, &insertStmt, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, ftsSQL, -1, &ftsStmt, nil) == SQLITE_OK else {
            if let insertStmt { sqlite3_finalize(insertStmt) }
            if let ftsStmt { sqlite3_finalize(ftsStmt) }
            return false
        }
        defer {
            sqlite3_finalize(insertStmt)
            sqlite3_finalize(ftsStmt)
        }

        for record in records {
            sqlite3_reset(insertStmt)
            sqlite3_clear_bindings(insertStmt)
            let keywordsJoined = record.keywords.joined(separator: ", ")

            bindText(insertStmt, 1, record.id)
            bindText(insertStmt, 2, record.libraryID)
            bindText(insertStmt, 3, record.kind)
            bindText(insertStmt, 4, record.name)
            bindText(insertStmt, 5, record.fileName)
            bindText(insertStmt, 6, record.path)
            sqlite3_bind_double(insertStmt, 7, record.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(insertStmt, 8, record.updatedAt.timeIntervalSince1970)
            sqlite3_bind_int(insertStmt, 9, Int32(record.width))
            sqlite3_bind_int(insertStmt, 10, Int32(record.height))
            if let d = record.duration { sqlite3_bind_double(insertStmt, 11, d) } else { sqlite3_bind_null(insertStmt, 11) }
            bindOptionalText(insertStmt, 12, record.appName)
            bindOptionalText(insertStmt, 13, record.bundleIdentifier)
            bindOptionalText(insertStmt, 14, record.windowTitle)
            bindOptionalText(insertStmt, 15, record.url)
            bindOptionalText(insertStmt, 16, record.domain)
            bindOptionalText(insertStmt, 17, record.documentPath)
            bindOptionalText(insertStmt, 18, record.repoName)
            bindOptionalText(insertStmt, 19, record.repoRoot)
            bindOptionalText(insertStmt, 20, record.gitBranch)
            bindOptionalText(insertStmt, 21, record.category)
            bindOptionalText(insertStmt, 22, record.aiTitle)
            bindOptionalText(insertStmt, 23, keywordsJoined.isEmpty ? nil : keywordsJoined)
            bindOptionalText(insertStmt, 24, record.ocrText)
            bindOptionalText(insertStmt, 25, record.transcript)
            bindOptionalText(insertStmt, 26, record.cloudURL)
            sqlite3_bind_int(insertStmt, 27, record.hasEdits ? 1 : 0)
            bindOptionalText(insertStmt, 28, record.recordingID)
            bindOptionalText(insertStmt, 29, record.packagePath)
            bindOptionalText(insertStmt, 30, record.platform)
            bindOptionalText(insertStmt, 31, record.interfaceKind)
            bindOptionalText(insertStmt, 32, record.visualDescription)
            bindOptionalText(insertStmt, 33, record.appearance)
            bindOptionalText(insertStmt, 34, Self.encodedColors(record.colors))
            bindOptionalText(insertStmt, 35, record.imageLabels.isEmpty ? nil : record.imageLabels.joined(separator: ", "))
            bindOptionalText(insertStmt, 36, record.historicalSearchText)
            bindOptionalText(insertStmt, 37, record.historicalSearchState)
            let historicalJSON = try? JSONEncoder().encode(record.historicalSearchFields)
            bindOptionalText(insertStmt, 38, historicalJSON.map { String(decoding: $0, as: UTF8.self) })
            guard sqlite3_step(insertStmt) == SQLITE_DONE else { return false }

            sqlite3_reset(ftsStmt)
            sqlite3_clear_bindings(ftsStmt)
            bindText(ftsStmt, 1, record.id)
            bindText(ftsStmt, 2, record.name)
            bindText(ftsStmt, 3, record.appName ?? "")
            bindText(ftsStmt, 4, record.windowTitle ?? "")
            bindText(ftsStmt, 5, record.url ?? "")
            bindText(ftsStmt, 6, record.domain ?? "")
            bindText(ftsStmt, 7, record.repoName ?? "")
            bindText(ftsStmt, 8, record.gitBranch ?? "")
            bindText(ftsStmt, 9, record.documentPath ?? "")
            func searchField(_ name: String, _ current: String) -> String { record.historicalSearchFields?[name] ?? current }
            bindText(ftsStmt, 10, searchField("category", record.category ?? ""))
            bindText(ftsStmt, 11, searchField("ai_title", record.aiTitle ?? ""))
            bindText(ftsStmt, 12, searchField("keywords", keywordsJoined))
            bindText(ftsStmt, 13, searchField("ocr_text", record.ocrText ?? record.historicalSearchText ?? ""))
            bindText(ftsStmt, 14, searchField("transcript", record.transcript ?? ""))
            let visualText = record.visualSearchText
            bindText(ftsStmt, 15, searchField("visual_description", record.visualDescription ?? ""))
            bindText(ftsStmt, 16, searchField("platform", visualText.platform))
            bindText(ftsStmt, 17, searchField("interface_kind", visualText.interfaceKind))
            bindText(ftsStmt, 18, searchField("appearance", visualText.appearance))
            bindText(ftsStmt, 19, searchField("colors", visualText.colors))
            bindText(ftsStmt, 20, searchField("image_labels", visualText.imageLabels))
            guard sqlite3_step(ftsStmt) == SQLITE_DONE else { return false }
        }

        let expected = records.compactMap { record in record.validationIdentity.map { (record.path, $0) } }
        let pixels = Dictionary(records.compactMap { record in record.validationPixelFingerprint.map { (record.path, $0) } }, uniquingKeysWith: { first, _ in first })
        guard expected.allSatisfy({ $0.1.matchesSource(at: URL(fileURLWithPath: $0.0), pixelFingerprint: pixels[$0.0]) }) else { return false }
        committed = exec("COMMIT;")
        if committed {
            validatedFiles = Dictionary(expected, uniquingKeysWith: { first, _ in first })
            validatedPixels = pixels
            currentViewReady = true
        }
        return committed
    }

    func search(_ query: CaptureSearchQuery) throws -> CaptureSearchPage {
        let allWordsMatch = Self.ftsExpression(from: query.query, wordMatch: .allWords)
        let sort: CaptureSearchSort = query.sort == .relevance && allWordsMatch == nil ? .newest : query.sort
        guard ensureOpen(), currentViewReady, filesUnchanged else { throw Failure.unavailable }
        queryFailed = false
        let limit = max(1, min(query.limit, CaptureSearchQuery.maximumLimit))
        let offset = max(0, min(query.offset, CaptureSearchQuery.maximumOffset))
        let window = offset + limit + 1
        var hits = searchRows(query, ftsMatch: allWordsMatch, wordMatch: allWordsMatch == nil ? nil : .allWords, sort: sort, limit: window)
        let anyWordMatch = Self.ftsExpression(from: query.query, wordMatch: .anyWord)
        if hits.count < window, let anyWordMatch, anyWordMatch != allWordsMatch {
            let allWordsIDs = Set(hits.map(\.record.id))
            let anyWordHits = searchRows(query, ftsMatch: anyWordMatch, wordMatch: .anyWord, sort: sort, limit: window + hits.count)
                .filter { !allWordsIDs.contains($0.record.id) }
            hits += anyWordHits.prefix(window - hits.count)
        }
        let total = countRows(query, ftsMatch: anyWordMatch ?? allWordsMatch)
        let pageEnd = offset + limit
        guard !queryFailed, filesUnchanged else { throw Failure.unavailable }
        return CaptureSearchPage(
            hits: Array(hits.dropFirst(offset).prefix(limit)),
            total: max(total, hits.count),
            offset: offset,
            nextOffset: hits.count > pageEnd ? pageEnd : nil,
            sort: sort
        )
    }

    func filterValues(valueLimit: Int) throws -> JSONValue {
        guard ensureOpen(), currentViewReady, filesUnchanged else { throw Failure.unavailable }
        queryFailed = false
        let iso = ISO8601DateFormatter()
        let captureCount = scalarInt("SELECT COUNT(*) FROM captures;")

        func counts(_ sql: String) -> [(value: String, extra: String?, count: Int)] {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { queryFailed = true; return [] }
            defer { sqlite3_finalize(stmt) }
            var rows: [(value: String, extra: String?, count: Int)] = []
            while true {
                let status = sqlite3_step(stmt)
                if status == SQLITE_DONE { break }
                guard status == SQLITE_ROW else { queryFailed = true; break }
                guard let value = colOptionalString(stmt, 0) else { continue }
                let extra = sqlite3_column_count(stmt) > 2 ? colOptionalString(stmt, 2) : nil
                rows.append((value: value, extra: extra, count: Int(sqlite3_column_int64(stmt, 1))))
            }
            return rows
        }

        func fixedValues(column: String, allowed: [String]) -> JSONValue {
            let found = Dictionary(
                counts("SELECT \(column), COUNT(*) FROM captures WHERE \(column) IS NOT NULL GROUP BY \(column);").map { ($0.value, $0.count) },
                uniquingKeysWith: +
            )
            let values = allowed.map { value -> JSONValue in
                ["value": .string(value), "count": .number(Double(found[value] ?? 0))]
            }
            let missing = scalarInt("SELECT COUNT(*) FROM captures WHERE \(column) IS NULL;")
            return ["values": .array(values), "capturesWithoutValue": .number(Double(missing))]
        }

        func openValues(column: String, extraColumn: String? = nil, extraKey: String? = nil) -> JSONValue {
            let extraSelect = extraColumn.map { ", MIN(\($0))" } ?? ""
            let rows = counts("""
            SELECT \(column), COUNT(*) AS capture_count\(extraSelect) FROM captures
            WHERE COALESCE(\(column), '') != ''
            GROUP BY \(column) ORDER BY capture_count DESC, \(column) ASC LIMIT \(valueLimit);
            """)
            let distinct = scalarInt("SELECT COUNT(DISTINCT \(column)) FROM captures WHERE COALESCE(\(column), '') != '';")
            let missing = scalarInt("SELECT COUNT(*) FROM captures WHERE COALESCE(\(column), '') = '';")
            let values = rows.map { row -> JSONValue in
                var object: [String: JSONValue] = ["value": .string(row.value), "count": .number(Double(row.count))]
                if let extraKey, let extra = row.extra { object[extraKey] = .string(extra) }
                return .object(object)
            }
            return [
                "values": .array(values),
                "distinctValueCount": .number(Double(distinct)),
                "listedValueCount": .number(Double(values.count)),
                "capturesWithoutValue": .number(Double(missing)),
            ]
        }

        let colorCounts = Dictionary(
            counts("""
            SELECT json_extract(color.value, '$.name') AS color_name, COUNT(DISTINCT c.id)
            FROM captures c, json_each(COALESCE(c.colors, '[]')) AS color
            GROUP BY color_name;
            """).map { ($0.value, $0.count) },
            uniquingKeysWith: +
        )
        let colorValues = CaptureVisualTraits.colorNames.map { name -> JSONValue in
            ["value": .string(name), "count": .number(Double(colorCounts[name] ?? 0))]
        }
        let capturesWithoutColors = scalarInt("SELECT COUNT(*) FROM captures WHERE colors IS NULL;")

        var dateRange: [String: JSONValue] = [:]
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT MIN(created_at), MAX(created_at) FROM captures;", -1, &stmt, nil) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW else {
            sqlite3_finalize(stmt)
            throw Failure.unavailable
        }
        if sqlite3_column_type(stmt, 0) != SQLITE_NULL {
            dateRange["oldest"] = .string(iso.string(from: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0))))
            dateRange["newest"] = .string(iso.string(from: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))))
        }
        sqlite3_finalize(stmt)

        let kindCounts = Dictionary(counts("SELECT kind, COUNT(*) FROM captures GROUP BY kind;").map { ($0.value, $0.count) }, uniquingKeysWith: +)

        let response: JSONValue = [
            "captureCount": .number(Double(captureCount)),
            "filters": [
                "kind": ["values": .array(["screenshot", "recording"].map { kind -> JSONValue in
                    ["value": .string(kind), "count": .number(Double(kindCounts[kind] ?? 0))]
                })],
                "platform": fixedValues(column: "platform", allowed: CapturePlatform.allCases.map(\.rawValue)),
                "interface_kind": fixedValues(column: "interface_kind", allowed: CaptureInterfaceKind.allCases.map(\.rawValue)),
                "appearance": fixedValues(column: "appearance", allowed: CaptureAppearance.allCases.map(\.rawValue)),
                "color": ["values": .array(colorValues), "capturesWithoutValue": .number(Double(capturesWithoutColors))],
                "category": fixedValues(column: "category", allowed: CaptureCategory.allCases.map(\.rawValue)),
                "app": openValues(column: "app_name", extraColumn: "bundle_id", extraKey: "bundleIdentifier"),
                "domain": openValues(column: "domain"),
                "repo": openValues(column: "repo_name"),
                "branch": openValues(column: "git_branch"),
                "date": .object(dateRange),
            ],
        ]
        guard !queryFailed, filesUnchanged else { throw Failure.unavailable }
        return response
    }

    private func scalarInt(_ sql: String) -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { queryFailed = true; return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { queryFailed = true; return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func filterClauses(_ query: CaptureSearchQuery, ftsMatch: String?) -> (whereSQL: String, bindings: [BindingValue]) {
        var clauses: [String] = []
        var bindings: [BindingValue] = []

        if let ftsMatch {
            clauses.append("captures_fts MATCH ?")
            bindings.append(.text(ftsMatch))
        }
        if let rawKind = query.kind?.lowercased(), !rawKind.isEmpty, rawKind != "all" {
            let normalized: String
            switch rawKind {
            case "screenshot", "screenshots", "image", "images": normalized = "screenshot"
            case "recording", "recordings", "video", "videos": normalized = "recording"
            default: normalized = rawKind
            }
            clauses.append("c.kind = ?")
            bindings.append(.text(normalized))
        }
        if let app = trimmedNonEmpty(query.app) {
            let pattern = "%\(app.lowercased())%"
            clauses.append("(LOWER(COALESCE(c.app_name, '')) LIKE ? OR LOWER(COALESCE(c.bundle_id, '')) LIKE ?)")
            bindings.append(.text(pattern))
            bindings.append(.text(pattern))
        }
        if let domain = trimmedNonEmpty(query.domain) {
            let pattern = "%\(domain.lowercased())%"
            clauses.append("(LOWER(COALESCE(c.domain, '')) LIKE ? OR LOWER(COALESCE(c.url, '')) LIKE ?)")
            bindings.append(.text(pattern))
            bindings.append(.text(pattern))
        }
        if let repo = trimmedNonEmpty(query.repo) {
            let pattern = "%\(repo.lowercased())%"
            clauses.append("(LOWER(COALESCE(c.repo_name, '')) LIKE ? OR LOWER(COALESCE(c.repo_root, '')) LIKE ?)")
            bindings.append(.text(pattern))
            bindings.append(.text(pattern))
        }
        if let branch = trimmedNonEmpty(query.branch) {
            let pattern = "%\(branch.lowercased())%"
            clauses.append("LOWER(COALESCE(c.git_branch, '')) LIKE ?")
            bindings.append(.text(pattern))
        }
        if let category = trimmedNonEmpty(query.category) {
            clauses.append("LOWER(COALESCE(c.category, '')) = ?")
            bindings.append(.text(category.lowercased()))
        }
        if let since = query.since {
            clauses.append("c.created_at >= ?")
            bindings.append(.double(since.timeIntervalSince1970))
        }
        if let until = query.until {
            clauses.append("c.created_at <= ?")
            bindings.append(.double(until.timeIntervalSince1970))
        }
        if let hasURL = query.hasURL {
            clauses.append(hasURL ? "COALESCE(c.url, '') != ''" : "COALESCE(c.url, '') = ''")
        }
        for (column, values) in [("platform", query.platforms), ("interface_kind", query.interfaceKinds), ("appearance", query.appearances)] where !values.isEmpty {
            clauses.append("c.\(column) IN (\(Self.placeholders(values.count)))")
            bindings.append(contentsOf: values.map { .text($0) })
        }
        if !query.colors.isEmpty {
            let shareCondition = query.minimumColorShare == nil ? "> 0" : ">= ?"
            clauses.append("""
            (SELECT COALESCE(SUM(json_extract(color.value, '$.share')), 0)
             FROM json_each(COALESCE(c.colors, '[]')) AS color
             WHERE json_extract(color.value, '$.name') IN (\(Self.placeholders(query.colors.count)))) \(shareCondition)
            """)
            bindings.append(contentsOf: query.colors.map { .text($0) })
            if let minimumColorShare = query.minimumColorShare {
                bindings.append(.double(minimumColorShare))
            }
        }

        let whereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        return (whereSQL, bindings)
    }

    private static func placeholders(_ count: Int) -> String {
        Array(repeating: "?", count: count).joined(separator: ", ")
    }

    private static func orderSQL(_ sort: CaptureSearchSort, ranked: Bool) -> String {
        switch sort {
        case .relevance: ranked ? "rank_score ASC, c.created_at DESC, c.id ASC" : "c.created_at DESC, c.id ASC"
        case .newest: "c.created_at DESC, c.id ASC"
        case .oldest: "c.created_at ASC, c.id ASC"
        }
    }

    private func bind(_ bindings: [BindingValue], to stmt: OpaquePointer?) {
        for (index, binding) in bindings.enumerated() {
            let col = Int32(index + 1)
            switch binding {
            case .text(let s): bindText(stmt, col, s)
            case .double(let d): sqlite3_bind_double(stmt, col, d)
            }
        }
    }

    private func countRows(_ query: CaptureSearchQuery, ftsMatch: String?) -> Int {
        let (whereSQL, bindings) = filterClauses(query, ftsMatch: ftsMatch)
        let sql = ftsMatch == nil
            ? "SELECT COUNT(*) FROM captures c \(whereSQL);"
            : "SELECT COUNT(*) FROM captures_fts JOIN captures c ON c.id = captures_fts.capture_id \(whereSQL);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { queryFailed = true; return 0 }
        defer { sqlite3_finalize(stmt) }
        bind(bindings, to: stmt)
        guard sqlite3_step(stmt) == SQLITE_ROW else { queryFailed = true; return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func searchRows(
        _ query: CaptureSearchQuery,
        ftsMatch: String?,
        wordMatch: WordMatch?,
        sort: CaptureSearchSort,
        limit: Int
    ) -> [CaptureSearchHit] {
        let (whereSQL, bindings) = filterClauses(query, ftsMatch: ftsMatch)
        let orderSQL = Self.orderSQL(sort, ranked: ftsMatch != nil)
        let sql: String
        if ftsMatch != nil {
            sql = """
            SELECT
                c.id, c.library_id, c.kind, c.name, c.file_name, c.path, c.created_at, c.updated_at,
                c.width, c.height, c.duration, c.app_name, c.bundle_id, c.window_title,
                c.url, c.domain, c.document_path, c.repo_name, c.repo_root, c.git_branch,
                c.category, c.ai_title, c.keywords, c.ocr_text, c.transcript,
                c.cloud_url, c.has_edits, c.recording_id, c.package_path,
                bm25(captures_fts, 0.0, 4.0, 3.0, 3.0, 3.0, 3.0, 3.0, 2.0, 2.0, 2.0, 4.0, 3.0, 1.0, 1.0, 2.0, 1.0, 1.0, 1.0, 1.0, 1.0) AS rank_score,
                snippet(captures_fts, -1, '', '', '…', 20) AS hit_snippet,
                c.platform, c.interface_kind, c.visual_description, c.appearance, c.colors, c.image_labels,
                c.historical_search_text, c.historical_search_state, c.historical_search_fields
            FROM captures_fts
            JOIN captures c ON c.id = captures_fts.capture_id
            \(whereSQL)
            ORDER BY \(orderSQL)
            LIMIT ?;
            """
        } else {
            sql = """
            SELECT
                c.id, c.library_id, c.kind, c.name, c.file_name, c.path, c.created_at, c.updated_at,
                c.width, c.height, c.duration, c.app_name, c.bundle_id, c.window_title,
                c.url, c.domain, c.document_path, c.repo_name, c.repo_root, c.git_branch,
                c.category, c.ai_title, c.keywords, c.ocr_text, c.transcript,
                c.cloud_url, c.has_edits, c.recording_id, c.package_path,
                NULL AS rank_score,
                NULL AS hit_snippet,
                c.platform, c.interface_kind, c.visual_description, c.appearance, c.colors, c.image_labels,
                c.historical_search_text, c.historical_search_state, c.historical_search_fields
            FROM captures c
            \(whereSQL)
            ORDER BY \(orderSQL)
            LIMIT ?;
            """
        }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { queryFailed = true; return [] }
        defer { sqlite3_finalize(stmt) }

        bind(bindings, to: stmt)
        sqlite3_bind_int(stmt, Int32(bindings.count + 1), Int32(limit))

        var hits: [CaptureSearchHit] = []
        while true {
                let status = sqlite3_step(stmt)
                if status == SQLITE_DONE { break }
                guard status == SQLITE_ROW else { queryFailed = true; break }
            let keywordsRaw = colOptionalString(stmt, 22) ?? ""
            let keywords = keywordsRaw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            var record = CaptureSearchRecord(
                id: colString(stmt, 0),
                libraryID: colString(stmt, 1),
                kind: colString(stmt, 2),
                name: colString(stmt, 3),
                fileName: colString(stmt, 4),
                path: colString(stmt, 5),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6)),
                updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7)),
                width: Int(sqlite3_column_int(stmt, 8)),
                height: Int(sqlite3_column_int(stmt, 9)),
                duration: sqlite3_column_type(stmt, 10) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, 10),
                appName: colOptionalString(stmt, 11),
                bundleIdentifier: colOptionalString(stmt, 12),
                windowTitle: colOptionalString(stmt, 13),
                url: colOptionalString(stmt, 14),
                domain: colOptionalString(stmt, 15),
                documentPath: colOptionalString(stmt, 16),
                repoName: colOptionalString(stmt, 17),
                repoRoot: colOptionalString(stmt, 18),
                gitBranch: colOptionalString(stmt, 19),
                category: colOptionalString(stmt, 20),
                aiTitle: colOptionalString(stmt, 21),
                keywords: keywords,
                ocrText: colOptionalString(stmt, 23),
                transcript: colOptionalString(stmt, 24),
                cloudURL: colOptionalString(stmt, 25),
                hasEdits: sqlite3_column_int(stmt, 26) != 0,
                recordingID: colOptionalString(stmt, 27),
                packagePath: colOptionalString(stmt, 28),
                platform: colOptionalString(stmt, 31),
                interfaceKind: colOptionalString(stmt, 32),
                visualDescription: colOptionalString(stmt, 33),
                appearance: colOptionalString(stmt, 34),
                colors: decodedColors(colOptionalString(stmt, 35)),
                imageLabels: (colOptionalString(stmt, 36) ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            )
            let score = sqlite3_column_type(stmt, 29) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, 29)
            record.historicalSearchText = colOptionalString(stmt, 37)
            record.historicalSearchState = colOptionalString(stmt, 38)
            if let fields = colOptionalString(stmt, 39) {
                do {
                    record.historicalSearchFields = try JSONDecoder().decode([String: String]?.self, from: Data(fields.utf8))
                } catch {
                    queryFailed = true
                    return []
                }
            }
            let snippet = colOptionalString(stmt, 30)
            hits.append(CaptureSearchHit(record: record, score: score, snippet: snippet, wordMatch: wordMatch))
        }
        return hits
    }

    enum WordMatch: Sendable {
        case allWords
        case anyWord

        var ftsOperator: String {
            switch self {
            case .allWords: " AND "
            case .anyWord: " OR "
            }
        }

        var resultValue: String {
            switch self {
            case .allWords: "all_words"
            case .anyWord: "any_word"
            }
        }
    }

    static func ftsExpression(from raw: String?, wordMatch: WordMatch) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let tokens = trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .map { token -> String in
                let escaped = String(token).replacingOccurrences(of: "\"", with: "\"\"")
                return "\"\(escaped)\"*"
            }
        guard !tokens.isEmpty else { return nil }
        return tokens.joined(separator: wordMatch.ftsOperator)
    }

    private static func encodedColors(_ colors: [CaptureColor]) -> String? {
        guard !colors.isEmpty, let data = try? JSONEncoder().encode(colors) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func decodedColors(_ json: String?) -> [CaptureColor] {
        guard let json else { return [] }
        guard let data = json.data(using: .utf8),
              let colors = try? JSONDecoder().decode([CaptureColor].self, from: data) else { queryFailed = true; return [] }
        return colors
    }

    private static let schemaVersion: Int32 = 2

    private func storedSchemaVersion() -> Int32? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? sqlite3_column_int(stmt, 0) : nil
    }

    private enum BindingValue {
        case text(String)
        case double(Double)
    }

    private func ensureOpen() -> Bool {
        if db != nil { return true }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let handle else {
            if let handle { sqlite3_close(handle) }
            return false
        }
        db = handle
        exec("PRAGMA journal_mode=WAL;")
        exec("PRAGMA synchronous=NORMAL;")
        guard let storedVersion = storedSchemaVersion() else {
            db = nil
            sqlite3_close(handle)
            return false
        }
        if storedVersion < Self.schemaVersion {
            exec("DROP TABLE IF EXISTS captures;")
            exec("DROP TABLE IF EXISTS captures_fts;")
        }
        exec("""
        CREATE TABLE IF NOT EXISTS captures (
            id TEXT PRIMARY KEY,
            library_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            name TEXT NOT NULL,
            file_name TEXT NOT NULL,
            path TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            width INTEGER NOT NULL,
            height INTEGER NOT NULL,
            duration REAL,
            app_name TEXT,
            bundle_id TEXT,
            window_title TEXT,
            url TEXT,
            domain TEXT,
            document_path TEXT,
            repo_name TEXT,
            repo_root TEXT,
            git_branch TEXT,
            category TEXT,
            ai_title TEXT,
            keywords TEXT,
            ocr_text TEXT,
            transcript TEXT,
            cloud_url TEXT,
            has_edits INTEGER NOT NULL DEFAULT 0,
            recording_id TEXT,
            package_path TEXT,
            platform TEXT,
            interface_kind TEXT,
            visual_description TEXT,
            appearance TEXT,
            colors TEXT,
            image_labels TEXT
        );
        """)
        exec("""
        CREATE VIRTUAL TABLE IF NOT EXISTS captures_fts USING fts5(
            capture_id UNINDEXED,
            name,
            app_name,
            window_title,
            url,
            domain,
            repo_name,
            git_branch,
            document_path,
            category,
            ai_title,
            keywords,
            ocr_text,
            transcript,
            visual_description,
            platform,
            interface_kind,
            appearance,
            colors,
            image_labels,
            tokenize='unicode61 remove_diacritics 2'
        );
        """)
        for column in ["historical_search_text", "historical_search_state", "historical_search_fields"] where !hasCaptureColumn(column) {
            guard exec("ALTER TABLE captures ADD COLUMN \(column) TEXT;") else {
                db = nil
                sqlite3_close(handle)
                return false
            }
        }
        exec("PRAGMA user_version = \(Self.schemaVersion);")
        return true
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    private func hasCaptureColumn(_ column: String) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(captures);", -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            if colString(statement, 1) == column { return true }
        }
        return false
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value, !value.isEmpty {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func colString(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }

    private func colOptionalString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        let s = String(cString: cStr)
        return s.isEmpty ? nil : s
    }

    private func trimmedNonEmpty(_ value: String?) -> String? {
        guard let t = value?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }
}

@MainActor
enum CaptureSearchCoordinator {
    static func snapshotRecords() -> [CaptureSearchRecord] {
        ScreenshotHistoryStore.shared.reload()
        let analyses = CaptureLibraryIndex.shared.analyses
        let historical = CaptureLibraryIndex.shared.historicalSearch
        var records: [CaptureSearchRecord] = []
        var seenRecordingPaths = Set<String>()

        for item in ScreenshotHistoryStore.shared.items {
            let libraryID: String
            let recordingID: String?
            let packagePath: String?
            if let session = item.recordingSession {
                let sessionPath = session.directoryURL.standardizedFileURL.path
                libraryID = "recording:\(sessionPath)"
                recordingID = AgentProjects.id(for: session)
                packagePath = session.directoryURL.path
                seenRecordingPaths.insert(sessionPath)
            } else {
                libraryID = item.id.uuidString
                recordingID = nil
                packagePath = nil
            }
            let analysis = analyses[libraryID]
            let source = item.source
            records.append(CaptureSearchRecord(
                id: item.id.uuidString,
                libraryID: libraryID,
                kind: item.isVideo ? "recording" : "screenshot",
                name: item.displayName ?? item.fileName,
                fileName: item.fileName,
                path: item.url.path,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt,
                width: item.pixelWidth,
                height: item.pixelHeight,
                duration: item.duration,
                appName: source?.appName,
                bundleIdentifier: source?.bundleIdentifier,
                windowTitle: source?.windowTitle,
                url: source?.url,
                domain: source?.domain,
                documentPath: source?.documentPath,
                repoName: source?.repoName,
                repoRoot: source?.repoRoot,
                gitBranch: source?.gitBranch,
                category: analysis?.category?.rawValue,
                aiTitle: analysis?.title,
                keywords: analysis?.keywords ?? [],
                ocrText: analysis?.text.isEmpty == false ? analysis?.text : nil,
                transcript: analysis?.transcript,
                cloudURL: item.cloudURL,
                hasEdits: item.hasEdits,
                recordingID: recordingID,
                packagePath: packagePath
            ).replacingAnalysis(with: analysis).addingHistoricalSearch(historical[libraryID]))
        }

        for session in RecordingSessionStore.allSessions() {
            let key = session.directoryURL.standardizedFileURL.path
            guard !seenRecordingPaths.contains(key) else { continue }
            let libraryID = "recording:\(key)"
            let manifest = session.loadCaptureManifest()
            let metadata = session.loadProjectMetadata()
            let analysis = analyses[libraryID]
            let source = manifest?.source
            let created = manifest?.createdAt ?? Date.distantPast
            let updated = metadata?.savedAt ?? metadata?.lastOpenedAt ?? created
            let recID = AgentProjects.id(for: session)
            records.append(CaptureSearchRecord(
                id: recID,
                libraryID: libraryID,
                kind: "recording",
                name: session.displayName,
                fileName: session.directoryURL.lastPathComponent,
                path: session.directoryURL.path,
                createdAt: created,
                updatedAt: updated,
                width: manifest?.pixelWidth ?? 0,
                height: manifest?.pixelHeight ?? 0,
                duration: manifest?.duration,
                appName: source?.appName,
                bundleIdentifier: source?.bundleIdentifier,
                windowTitle: source?.windowTitle,
                url: source?.url,
                domain: source?.domain,
                documentPath: source?.documentPath,
                repoName: source?.repoName,
                repoRoot: source?.repoRoot,
                gitBranch: source?.gitBranch,
                category: analysis?.category?.rawValue,
                aiTitle: analysis?.title,
                keywords: analysis?.keywords ?? [],
                ocrText: analysis?.text.isEmpty == false ? analysis?.text : nil,
                transcript: analysis?.transcript,
                cloudURL: nil,
                hasEdits: session.hasSavedProject || session.hasUnsavedDraft,
                recordingID: recID,
                packagePath: session.directoryURL.path
            ).replacingAnalysis(with: analysis).addingHistoricalSearch(historical[libraryID]))
        }

        return records
    }

    @discardableResult
    static func syncNow() async -> Bool {
        await CaptureLibraryIndex.shared.ensureLoaded()
        guard CaptureLibraryIndex.shared.isLoaded else { return false }
        await CaptureLibraryIndex.shared.refreshSourceValidation()
        let records = snapshotRecords()
        return await CaptureSearchDatabase.shared.sync(records: records)
    }

    static func scheduleSync() {
        Task {
            await syncNow()
        }
    }
}
