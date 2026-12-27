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
        var statement: OpaquePointer?
        let condition = "FROM captures WHERE kind = 'screenshot' AND "
        let historicalSQL = "SELECT id, library_id, path, has_edits, COALESCE(NULLIF(ocr_text, ''), historical_search_text), historical_search_state " + condition + "(length(ocr_text) > 0 OR length(historical_search_text) > 0)"
        if sqlite3_prepare_v2(database, historicalSQL, -1, &statement, nil) != SQLITE_OK {
            sqlite3_finalize(statement)
            statement = nil
            guard sqlite3_prepare_v2(database, "SELECT id, library_id, path, has_edits, ocr_text, NULL " + condition + "length(ocr_text) > 0", -1, &statement, nil) == SQLITE_OK else { throw Failure.unreadableSearch }
        }
        defer { sqlite3_finalize(statement) }
        var result: [String: PriorSearchRow] = [:]
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW,
                  let id = sqlite3_column_text(statement, 0), let libraryID = sqlite3_column_text(statement, 1),
                  let path = sqlite3_column_text(statement, 2), let text = sqlite3_column_text(statement, 4) else { throw Failure.unreadableSearch }
            let failed = sqlite3_column_text(statement, 5).map { String(cString: $0) == "unverified_failed" } ?? false
            result[String(cString: libraryID)] = PriorSearchRow(id: String(cString: id), path: String(cString: path),
                hasEdits: sqlite3_column_int(statement, 3) != 0, text: String(cString: text), state: failed ? .failed : .pending)
        }
        return result
    }

    static func previousSearchText(directory: URL, historyDirectory: URL, history: [String: CaptureAnalysisRepair.HistoryEntry], cohortOverride: CaptureHistoricalSearchCohort? = nil) throws -> [String: (ScreenshotFileIdentity, String, CaptureHistoricalSearch.State)] {
        let cohort = try cohortOverride ?? self.cohort(in: directory)
        let rows = try previousRows(directory: directory)
        var result: [String: (ScreenshotFileIdentity, String, CaptureHistoricalSearch.State)] = [:]
        for (id, entry) in rows {
            guard let row = history[id], row.hasEdits != true, !entry.hasEdits, entry.id == id,
                  URL(fileURLWithPath: entry.path).standardizedFileURL == historyDirectory.appendingPathComponent(row.fileName).standardizedFileURL else { continue }
            guard let identity = cohort?.identities[id],
                  ScreenshotFileIdentity.read(historyDirectory.appendingPathComponent(row.fileName)) == identity else { continue }
            result[id] = (identity, entry.text, entry.state)
        }
        return result
    }
}
