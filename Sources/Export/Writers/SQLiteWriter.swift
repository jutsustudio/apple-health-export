import Foundation
import SQLite3

enum SQLiteError: LocalizedError {
    case open(String)
    case statement(String)

    var errorDescription: String? {
        switch self {
        case .open(let message): "Could not open the database: \(message)"
        case .statement(let message): "SQLite rejected a statement: \(message)"
        }
    }
}

/// Daily totals in the schema `healthkit-rs` writes.
///
/// Unlike the other writers this one holds state: a daily table cannot be
/// emitted until the last sample of the day has been seen. What it holds is
/// the aggregate — a few hundred thousand small rows at most — never the
/// samples themselves.
final class SQLiteWriter: ExportWriter {
    static let format = ExportFormat.sqlite

    private static let schema = """
    CREATE TABLE IF NOT EXISTS daily_metrics (
        date    TEXT NOT NULL,
        metric  TEXT NOT NULL,
        unit    TEXT,
        sum     REAL NOT NULL,
        avg     REAL NOT NULL,
        min     REAL NOT NULL,
        max     REAL NOT NULL,
        samples INTEGER NOT NULL,
        sources INTEGER NOT NULL,
        PRIMARY KEY (date, metric)
    ) WITHOUT ROWID;

    CREATE TABLE IF NOT EXISTS sleep_stages (
        date     TEXT NOT NULL,
        stage    TEXT NOT NULL,
        minutes  REAL NOT NULL,
        episodes INTEGER NOT NULL,
        PRIMARY KEY (date, stage)
    ) WITHOUT ROWID;

    CREATE TABLE IF NOT EXISTS workouts_daily (
        date        TEXT NOT NULL,
        activity    TEXT NOT NULL,
        sessions    INTEGER NOT NULL,
        minutes     REAL NOT NULL,
        distance_km REAL NOT NULL,
        energy_kcal REAL NOT NULL,
        PRIMARY KEY (date, activity)
    ) WITHOUT ROWID;

    CREATE TABLE IF NOT EXISTS activity_summary (
        date              TEXT PRIMARY KEY,
        active_energy     REAL,
        active_energy_goal REAL,
        exercise_min      REAL,
        exercise_goal     REAL,
        stand_hours       REAL,
        stand_goal        REAL,
        move_min          REAL,
        move_goal         REAL
    ) WITHOUT ROWID;
    """

    private let url: URL
    private var aggregator = DailyAggregator()
    private var written: Int64 = 0

    init(directory: URL) throws {
        url = directory.appendingPathComponent("health.db")
    }

    var files: [URL] { FileManager.default.fileExists(atPath: url.path) ? [url] : [] }
    var bytesWritten: Int64 { written }

    func append(_ events: [ExportEvent]) throws {
        for event in events {
            switch event {
            case .record(let record): aggregator.add(record)
            case .workout(let workout): aggregator.add(workout)
            case .activitySummary(let summary): aggregator.add(summary)
            // A correlation adds no numbers of its own: its members already
            // arrived through their own types.
            case .correlation, .electrocardiogram, .characteristic: continue
            }
        }
    }

    func finish() throws {
        try? FileManager.default.removeItem(at: url)
        var handle: OpaquePointer?
        guard sqlite3_open(url.path, &handle) == SQLITE_OK, let database = handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(handle)
            throw SQLiteError.open(message)
        }
        defer { sqlite3_close(database) }

        // No journal: the database is written once, in one transaction, and
        // never reopened for writing. WAL only left health.db-wal and
        // health.db-shm sitting in the export beside it.
        try execute(database, "PRAGMA journal_mode = OFF;")
        try execute(database, "PRAGMA synchronous = OFF;")
        try execute(database, Self.schema)
        try execute(database, "BEGIN;")

        try insert(database, "INSERT INTO daily_metrics VALUES (?,?,?,?,?,?,?,?,?)", aggregator.metricRows()) {
            bind($0, 1, $1.date)
            bind($0, 2, $1.metric)
            bind($0, 3, $1.unit)
            sqlite3_bind_double($0, 4, $1.accumulator.sum)
            sqlite3_bind_double($0, 5, $1.accumulator.average)
            sqlite3_bind_double($0, 6, $1.accumulator.min)
            sqlite3_bind_double($0, 7, $1.accumulator.max)
            sqlite3_bind_int64($0, 8, Int64($1.accumulator.samples))
            sqlite3_bind_int64($0, 9, Int64($1.sources))
        }

        try insert(database, "INSERT INTO sleep_stages VALUES (?,?,?,?)", aggregator.sleepRows()) {
            bind($0, 1, $1.date)
            bind($0, 2, $1.stage)
            sqlite3_bind_double($0, 3, $1.minutes)
            sqlite3_bind_int64($0, 4, Int64($1.episodes))
        }

        try insert(database, "INSERT INTO workouts_daily VALUES (?,?,?,?,?,?)", aggregator.workoutRows()) {
            bind($0, 1, $1.date)
            bind($0, 2, $1.activity)
            sqlite3_bind_int64($0, 3, Int64($1.sessions))
            sqlite3_bind_double($0, 4, $1.minutes)
            sqlite3_bind_double($0, 5, $1.distanceKm)
            sqlite3_bind_double($0, 6, $1.energyKcal)
        }

        try insert(database, "INSERT INTO activity_summary VALUES (?,?,?,?,?,?,?,?,?)", aggregator.summaryRows()) {
            bind($0, 1, $1.0)
            sqlite3_bind_double($0, 2, $1.1.activeEnergy)
            sqlite3_bind_double($0, 3, $1.1.activeEnergyGoal)
            sqlite3_bind_double($0, 4, $1.1.exerciseMinutes)
            sqlite3_bind_double($0, 5, $1.1.exerciseGoal)
            sqlite3_bind_double($0, 6, $1.1.standHours)
            sqlite3_bind_double($0, 7, $1.1.standGoal)
            bindOptional($0, 8, $1.1.moveMinutes)
            bindOptional($0, 9, $1.1.moveGoal)
        }

        try execute(database, "COMMIT;")
        written = Int64((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0)
    }

    // MARK: - SQLite plumbing

    private func execute(_ database: OpaquePointer, _ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(error)
            throw SQLiteError.statement(message)
        }
    }

    private func insert<Row>(
        _ database: OpaquePointer,
        _ sql: String,
        _ rows: [Row],
        _ bindRow: (OpaquePointer, Row) -> Void
    ) throws {
        guard !rows.isEmpty else { return }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let prepared = statement else {
            throw SQLiteError.statement(String(cString: sqlite3_errmsg(database)))
        }
        defer { sqlite3_finalize(prepared) }

        for row in rows {
            bindRow(prepared, row)
            guard sqlite3_step(prepared) == SQLITE_DONE else {
                throw SQLiteError.statement(String(cString: sqlite3_errmsg(database)))
            }
            sqlite3_reset(prepared)
            sqlite3_clear_bindings(prepared)
        }
    }

    /// SQLite must copy the string: the Swift value is gone by the next row.
    private func bind(_ statement: OpaquePointer, _ index: Int32, _ value: String?) {
        guard let value else {
            sqlite3_bind_null(statement, index)
            return
        }
        sqlite3_bind_text(statement, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }

    private func bindOptional(_ statement: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value {
            sqlite3_bind_double(statement, index, value)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }
}
