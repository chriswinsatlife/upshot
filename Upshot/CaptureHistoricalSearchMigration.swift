import Foundation
import SQLite3

nonisolated enum CaptureHistoricalSearchMigration {
    static let fileName = "Historical Search Migration.json"

    enum Failure: Error { case unreadableSearch, incompleteImport }

    struct PriorSearchRow: Sendable {
        var id: String
        var path: String
        var hasEdits: Bool
        var text: String
        var state: CaptureHistoricalSearch.State
        var requiresAnalysis: Bool
        var fields: [String: String]
    }

    static func cohort(in directory: URL) throws -> CaptureHistoricalSearchCohort? {
        let url = directory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(CaptureHistoricalSearchCohort.self, from: Data(contentsOf: url))
    }

    static func previousRows(directory: URL) throws -> [String: PriorSearchRow] {
        let url = directory.appendingPathComponent("search.sqlite")
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(database)
            throw Failure.unreadableSearch
        }
        defer { sqlite3_close(database) }
        var schema: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA table_info(captures)", -1, &schema, nil) == SQLITE_OK else { throw Failure.unreadableSearch }
        var columns: Set<String> = []
        while true {
            let status = sqlite3_step(schema)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW, let name = sqlite3_column_text(schema, 1) else {
                sqlite3_finalize(schema)
                throw Failure.unreadableSearch
            }
            columns.insert(String(cString: name))
        }
        sqlite3_finalize(schema)
        guard columns.contains("ocr_text") else { throw Failure.unreadableSearch }
        var statement: OpaquePointer?
        let text = columns.contains("historical_search_text") ? "COALESCE(NULLIF(ocr_text, ''), historical_search_text, '')" : "COALESCE(ocr_text, '')"
        let state = columns.contains("historical_search_state") ? "historical_search_state" : "NULL"
        let derivedColumns = ["ocr_text", "historical_search_text", "ai_title", "keywords", "category", "visual_description", "platform", "interface_kind", "appearance", "colors", "image_labels"].filter { columns.contains($0) }
        let requiresAnalysis = derivedColumns.map { "length(COALESCE(\($0), '')) > \(["colors", "image_labels"].contains($0) ? 2 : 0)" }.joined(separator: " OR ")
        guard sqlite3_prepare_v2(database, "SELECT id, library_id, path, has_edits, \(text), \(state), (\(requiresAnalysis)) FROM captures WHERE kind = 'screenshot'", -1, &statement, nil) == SQLITE_OK else { throw Failure.unreadableSearch }
        defer { sqlite3_finalize(statement) }
        let fieldNames = ["ocr_text", "ai_title", "keywords", "category", "visual_description", "platform", "interface_kind", "appearance", "colors", "image_labels"]
        var fieldStatement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT " + fieldNames.joined(separator: ",") + " FROM captures_fts WHERE capture_id = ?", -1, &fieldStatement, nil) == SQLITE_OK, let fieldStatement else { throw Failure.unreadableSearch }
        defer { sqlite3_finalize(fieldStatement) }
        var result: [String: PriorSearchRow] = [:]
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW,
                  let id = sqlite3_column_text(statement, 0), let libraryID = sqlite3_column_text(statement, 1),
                  let path = sqlite3_column_text(statement, 2), let text = sqlite3_column_text(statement, 4) else { throw Failure.unreadableSearch }
            let failed = sqlite3_column_text(statement, 5).map { String(cString: $0) == "unverified_failed" }
                ?? (columns.contains("historical_search_text") && !columns.contains("historical_search_state"))
            let key = String(cString: libraryID)
            guard result[key] == nil else { throw Failure.unreadableSearch }
            sqlite3_reset(fieldStatement)
            sqlite3_clear_bindings(fieldStatement)
            sqlite3_bind_text(fieldStatement, 1, id, -1, nil)
            guard sqlite3_step(fieldStatement) == SQLITE_ROW else { throw Failure.unreadableSearch }
            var fields: [String: String] = [:]
            for (index, name) in fieldNames.enumerated() {
                if let value = sqlite3_column_text(fieldStatement, Int32(index)) {
                    let string = String(cString: value)
                    if !string.isEmpty { fields[name] = string }
                }
            }
            guard sqlite3_step(fieldStatement) == SQLITE_DONE else { throw Failure.unreadableSearch }
            result[key] = PriorSearchRow(id: String(cString: id), path: String(cString: path),
                hasEdits: sqlite3_column_int(statement, 3) != 0, text: String(cString: text), state: failed ? .failed : .pending,
                requiresAnalysis: sqlite3_column_int(statement, 6) != 0, fields: fields)
        }
        return result
    }

    static func previousSearchText(directory: URL, historyDirectory: URL, history: [String: CaptureAnalysisRepair.HistoryEntry], cohortOverride: CaptureHistoricalSearchCohort? = nil) throws -> [String: (ScreenshotFileIdentity, String, CaptureHistoricalSearch.State)] {
        let cohort = try cohortOverride ?? self.cohort(in: directory)
        let rows = try previousRows(directory: directory)
        var result: [String: (ScreenshotFileIdentity, String, CaptureHistoricalSearch.State)] = [:]
        for (id, entry) in rows {
            guard !entry.fields.isEmpty, let row = history[id], row.hasEdits != true, !entry.hasEdits, entry.id == id,
                  URL(fileURLWithPath: entry.path).standardizedFileURL == historyDirectory.appendingPathComponent(row.fileName).standardizedFileURL else { continue }
            guard let identity = cohort?.identities[id],
                  let current = ScreenshotFileIdentity.read(historyDirectory.appendingPathComponent(row.fileName)),
                  identity.hasSameContentAttributes(as: current) else { continue }
            result[id] = (current, entry.text, entry.state)
        }
        return result
    }
}
