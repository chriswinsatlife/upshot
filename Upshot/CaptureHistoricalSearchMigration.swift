import Foundation
import SQLite3

nonisolated enum CaptureHistoricalSearchMigration {
    static let fileName = "Historical Search Migration.json"

    static func cohort(in directory: URL) -> CaptureHistoricalSearchCohort? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(CaptureHistoricalSearchCohort.self, from: data)
    }

    static func previousSearchText(directory: URL, historyDirectory: URL, history: [String: CaptureAnalysisRepair.HistoryEntry]) -> [String: (ScreenshotFileIdentity, String)] {
        guard let cohort = cohort(in: directory) else { return [:] }
        var database: OpaquePointer?
        guard sqlite3_open_v2(directory.appendingPathComponent("search.sqlite").path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(database)
            return [:]
        }
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database,
            "SELECT ocr_text FROM captures WHERE library_id = ? AND id = ? AND kind = 'screenshot' AND has_edits = 0 AND length(ocr_text) > 0", -1,
            &statement, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(statement) }
        var result: [String: (ScreenshotFileIdentity, String)] = [:]
        for (id, identity) in cohort.identities {
            guard let row = history[id], row.hasEdits != true,
                  ScreenshotFileIdentity.read(historyDirectory.appendingPathComponent(row.fileName)) == identity else { continue }
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            _ = id.withCString { sqlite3_bind_text(statement, 1, $0, -1, transient) }
            _ = id.withCString { sqlite3_bind_text(statement, 2, $0, -1, transient) }
            if sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) {
                result[id] = (identity, String(cString: text))
            }
        }
        return result
    }
}
