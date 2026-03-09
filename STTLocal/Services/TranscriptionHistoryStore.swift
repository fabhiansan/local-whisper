import Foundation
import SQLite3

enum TranscriptionHistoryStore {
    static let maxDefaultHistory = 50

    private static let tableName = "transcription_history"
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static var appSupportDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("STTLocal", isDirectory: true)
    }

    private static var databaseURL: URL {
        appSupportDir.appendingPathComponent("transcription_history.sqlite")
    }

    private static var legacyJSONURL: URL {
        appSupportDir.appendingPathComponent("transcription_history.json")
    }

    static func loadHistory(limit: Int = maxDefaultHistory) -> [FileTranscriptionResult] {
        migrateLegacyJSONIfNeeded()

        guard let db = openDatabase() else { return [] }
        defer { sqlite3_close(db) }

        let sql = """
        SELECT id, file_name, file_url, date, audio_duration, speaker_count, segments_json
        FROM \(tableName)
        ORDER BY date DESC
        LIMIT ?;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int(statement, 1, Int32(max(0, limit)))

        var results: [FileTranscriptionResult] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let result = rowToResult(statement) {
                results.append(result)
            }
        }
        return results
    }

    static func upsert(_ result: FileTranscriptionResult) {
        guard let db = openDatabase() else { return }
        defer { sqlite3_close(db) }
        upsert(result, in: db)
    }

    static func delete(id: UUID) {
        guard let db = openDatabase() else { return }
        defer { sqlite3_close(db) }

        let sql = "DELETE FROM \(tableName) WHERE id = ?;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }

        bindText(id.uuidString, to: 1, in: statement)
        _ = sqlite3_step(statement)
    }

    static func prune(keeping limit: Int) {
        guard let db = openDatabase() else { return }
        defer { sqlite3_close(db) }
        prune(keeping: limit, in: db)
    }

    // MARK: - Private

    private static func openDatabase() -> OpaquePointer? {
        try? FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(databaseURL.path, &db, flags, nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }
            return nil
        }

        guard ensureSchema(in: db) else {
            sqlite3_close(db)
            return nil
        }

        return db
    }

    private static func ensureSchema(in db: OpaquePointer?) -> Bool {
        let createTable = """
        CREATE TABLE IF NOT EXISTS \(tableName) (
            id TEXT PRIMARY KEY,
            file_name TEXT NOT NULL,
            file_url TEXT,
            date REAL NOT NULL,
            audio_duration REAL NOT NULL,
            speaker_count INTEGER NOT NULL,
            segments_json TEXT NOT NULL
        );
        """

        let createIndex = """
        CREATE INDEX IF NOT EXISTS idx_transcription_history_date
        ON \(tableName)(date DESC);
        """

        return execute(createTable, in: db) && execute(createIndex, in: db)
    }

    private static func execute(_ sql: String, in db: OpaquePointer?) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    private static func upsert(_ result: FileTranscriptionResult, in db: OpaquePointer?) {
        let segmentsData = (try? JSONEncoder().encode(result.segments)) ?? Data("[]".utf8)
        let segmentsJSON = String(data: segmentsData, encoding: .utf8) ?? "[]"

        let sql = """
        INSERT INTO \(tableName) (
            id, file_name, file_url, date, audio_duration, speaker_count, segments_json
        ) VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            file_name = excluded.file_name,
            file_url = excluded.file_url,
            date = excluded.date,
            audio_duration = excluded.audio_duration,
            speaker_count = excluded.speaker_count,
            segments_json = excluded.segments_json;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }

        bindText(result.id.uuidString, to: 1, in: statement)
        bindText(result.fileName, to: 2, in: statement)
        if let fileURL = result.fileURL?.absoluteString {
            bindText(fileURL, to: 3, in: statement)
        } else {
            sqlite3_bind_null(statement, 3)
        }
        sqlite3_bind_double(statement, 4, result.date.timeIntervalSince1970)
        sqlite3_bind_double(statement, 5, Double(result.audioDuration))
        sqlite3_bind_int(statement, 6, Int32(result.speakerCount))
        bindText(segmentsJSON, to: 7, in: statement)

        _ = sqlite3_step(statement)
    }

    private static func prune(keeping limit: Int, in db: OpaquePointer?) {
        let boundedLimit = max(0, limit)
        let sql = """
        DELETE FROM \(tableName)
        WHERE id IN (
            SELECT id
            FROM \(tableName)
            ORDER BY date DESC
            LIMIT -1 OFFSET ?
        );
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int(statement, 1, Int32(boundedLimit))
        _ = sqlite3_step(statement)
    }

    private static func rowToResult(_ statement: OpaquePointer?) -> FileTranscriptionResult? {
        guard
            let idString = columnText(0, from: statement),
            let id = UUID(uuidString: idString),
            let fileName = columnText(1, from: statement),
            let segmentsJSON = columnText(6, from: statement),
            let segmentsData = segmentsJSON.data(using: .utf8),
            let segments = try? JSONDecoder().decode([SpeakerSegment].self, from: segmentsData)
        else {
            return nil
        }

        let fileURL = columnText(2, from: statement).flatMap(URL.init(string:))
        let date = Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))
        let audioDuration = Float(sqlite3_column_double(statement, 4))
        let speakerCount = Int(sqlite3_column_int(statement, 5))

        return FileTranscriptionResult(
            id: id,
            fileName: fileName,
            fileURL: fileURL,
            date: date,
            audioDuration: audioDuration,
            segments: segments,
            speakerCount: speakerCount
        )
    }

    private static func bindText(_ value: String, to index: Int32, in statement: OpaquePointer?) {
        sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
    }

    private static func columnText(_ index: Int32, from statement: OpaquePointer?) -> String? {
        guard let cString = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: cString)
    }

    private static func rowCount(in db: OpaquePointer?) -> Int {
        let sql = "SELECT COUNT(*) FROM \(tableName);"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(statement, 0))
    }

    private static func migrateLegacyJSONIfNeeded() {
        guard let data = try? Data(contentsOf: legacyJSONURL),
              let legacyHistory = try? JSONDecoder().decode([FileTranscriptionResult].self, from: data),
              !legacyHistory.isEmpty else { return }

        guard let db = openDatabase() else { return }
        defer { sqlite3_close(db) }

        guard rowCount(in: db) == 0 else {
            try? FileManager.default.removeItem(at: legacyJSONURL)
            return
        }

        for result in legacyHistory {
            upsert(result, in: db)
        }
        prune(keeping: maxDefaultHistory, in: db)
        try? FileManager.default.removeItem(at: legacyJSONURL)
    }
}
