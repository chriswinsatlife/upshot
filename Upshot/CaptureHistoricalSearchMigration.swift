import Foundation
import SQLite3

nonisolated enum CaptureHistoricalSearchMigration {
    static let fileName = "Historical Search Migration.json"

    static func cohort(in directory: URL) -> CaptureHistoricalSearchCohort? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(CaptureHistoricalSearchCohort.self, from: data)
    }

    static func previousSearchText(directory: URL, historyDirectory: URL, history: [String: CaptureAnalysisRepair.HistoryEntry], cohortOverride: CaptureHistoricalSearchCohort? = nil) -> [String: (ScreenshotFileIdentity, String, CaptureHistoricalSearch.State)] {
        guard let cohort = cohortOverride ?? cohort(in: directory) else { return [:] }
        var database: OpaquePointer?
        guard sqlite3_open_v2(directory.appendingPathComponent("search.sqlite").path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(database)
            return [:]
        }
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        let condition = "FROM captures WHERE library_id = ? AND id = ? AND kind = 'screenshot' AND has_edits = 0 AND "
        let historicalSQL = "SELECT COALESCE(NULLIF(ocr_text, ''), historical_search_text), historical_search_state " + condition + "(length(ocr_text) > 0 OR length(historical_search_text) > 0)"
        if sqlite3_prepare_v2(database, historicalSQL, -1, &statement, nil) != SQLITE_OK {
            sqlite3_finalize(statement)
            statement = nil
            guard sqlite3_prepare_v2(database, "SELECT ocr_text, NULL " + condition + "length(ocr_text) > 0", -1, &statement, nil) == SQLITE_OK else { return [:] }
        }
        defer { sqlite3_finalize(statement) }
        var result: [String: (ScreenshotFileIdentity, String, CaptureHistoricalSearch.State)] = [:]
        for (id, identity) in cohort.identities {
            guard let row = history[id], row.hasEdits != true,
                  ScreenshotFileIdentity.read(historyDirectory.appendingPathComponent(row.fileName)) == identity else { continue }
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            _ = id.withCString { sqlite3_bind_text(statement, 1, $0, -1, transient) }
            _ = id.withCString { sqlite3_bind_text(statement, 2, $0, -1, transient) }
            if sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) {
                let failed = sqlite3_column_text(statement, 1).map { String(cString: $0) == "unverified_failed" } ?? false
                result[id] = (identity, String(cString: text), failed ? .failed : .pending)
            }
        }
        return result
    }
}
