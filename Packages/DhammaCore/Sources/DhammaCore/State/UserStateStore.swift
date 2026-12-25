import Foundation
import GRDB

public enum SyncableRecordKind: String, Codable, Sendable {
    case favorite = "Favorite"
    case history = "History"
    case resume = "Resume"
    case bookmark = "Bookmark"
    case completed = "Completed"
    case meditation = "Meditation"
    case queue = "Queue"
    case settings = "Settings"
}

public struct PendingSyncChange: Equatable, Hashable, Codable, Sendable {
    public let recordKind: SyncableRecordKind
    public let recordKey: String
    public let isDeletion: Bool
    public let updatedAt: Int64

    public init(recordKind: SyncableRecordKind, recordKey: String, isDeletion: Bool, updatedAt: Int64) {
        self.recordKind = recordKind
        self.recordKey = recordKey
        self.isDeletion = isDeletion
        self.updatedAt = updatedAt
    }
}

/// Per-user local SQLite store (`state.sqlite`) managing favorites, history, resume positions,
/// playback queue, settings, local-only downloads, and CloudKit `CKSyncEngine` change tracking.
public final class UserStateStore: Sendable {
    let dbWriter: any DatabaseWriter

    public init(databaseURL: URL) throws {
        let dir = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var config = Configuration()
        config.busyMode = .timeout(5.0)
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA synchronous = NORMAL")
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        let pool = try DatabasePool(path: databaseURL.path, configuration: config)
        self.dbWriter = pool
        try Self.migrate(pool)
    }

    public init(inMemory: Bool = true) throws {
        var config = Configuration()
        config.busyMode = .timeout(5.0)
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        let queue = try DatabaseQueue(configuration: config)
        self.dbWriter = queue
        try Self.migrate(queue)
    }

    /// Creates a fallback in-memory store without force-unwrapping. Throws only if SQLite itself cannot initialize.
    public static func openFallbackInMemory() -> UserStateStore? {
        try? UserStateStore(inMemory: true)
    }

    private static func migrate(_ writer: any DatabaseWriter) throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_initial_state") { db in
            try db.execute(sql: """
            CREATE TABLE IF NOT EXISTS favorites (
                talk_id INTEGER PRIMARY KEY,
                added_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS history (
                talk_id INTEGER PRIMARY KEY,
                played_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS resume (
                talk_id INTEGER PRIMARY KEY,
                position REAL NOT NULL,
                duration REAL NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS downloads (
                talk_id INTEGER PRIMARY KEY,
                file_name TEXT NOT NULL,
                file_size INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS queue (
                position INTEGER PRIMARY KEY,
                talk_id INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS kv_store (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS sync_pending (
                record_kind TEXT NOT NULL,
                record_key TEXT NOT NULL,
                is_deletion INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL,
                PRIMARY KEY (record_kind, record_key)
            );
            """)
        }
        migrator.registerMigration("v2_sync_metadata_and_bookmarks") { db in
            try db.execute(sql: """
            CREATE TABLE IF NOT EXISTS sync_record_metadata (
                record_kind TEXT NOT NULL,
                record_key TEXT NOT NULL,
                system_fields BLOB NOT NULL,
                PRIMARY KEY (record_kind, record_key)
            );
            CREATE TABLE IF NOT EXISTS bookmarks (
                id TEXT PRIMARY KEY,
                talk_id INTEGER NOT NULL,
                position REAL NOT NULL DEFAULT 0,
                page_index INTEGER,
                note TEXT NOT NULL DEFAULT '',
                created_at INTEGER NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_bookmarks_talk_id ON bookmarks(talk_id, created_at DESC);
            """)
            let columns = try Row.fetchAll(db, sql: "PRAGMA table_info(resume)")
            let hasPageIndex = columns.contains { ($0["name"] as String?) == "page_index" }
            if !hasPageIndex {
                try db.execute(sql: "ALTER TABLE resume ADD COLUMN page_index INTEGER NOT NULL DEFAULT 0")
            }
        }
        migrator.registerMigration("v3_completed_talks_and_meditation") { db in
            try db.execute(sql: """
            CREATE TABLE IF NOT EXISTS completed_talks (
                talk_id INTEGER PRIMARY KEY,
                completed_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS meditation_sessions (
                id TEXT PRIMARY KEY,
                duration_seconds INTEGER NOT NULL,
                bell_interval_seconds INTEGER NOT NULL DEFAULT 0,
                talk_id INTEGER,
                completed_at INTEGER NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_meditation_completed ON meditation_sessions(completed_at DESC);
            """)
        }
        try migrator.migrate(writer)
    }

    public func snapshot() async throws -> UserStateSnapshot {
        try await dbWriter.read { db in
            let favorites = try Row.fetchAll(
                db,
                sql: "SELECT talk_id, added_at FROM favorites ORDER BY added_at DESC"
            ).map { row in
                FavoriteEntry(talkId: row["talk_id"], addedAt: row["added_at"])
            }

            let history = try Row.fetchAll(
                db,
                sql: "SELECT talk_id, played_at FROM history ORDER BY played_at DESC LIMIT 200"
            ).map { row in
                HistoryEntry(talkId: row["talk_id"], playedAt: row["played_at"])
            }

            var resumes: [Int64: ResumeEntry] = [:]
            for row in try Row.fetchAll(
                db,
                sql: "SELECT talk_id, position, duration, page_index, updated_at FROM resume"
            ) {
                let entry = ResumeEntry(
                    talkId: row["talk_id"],
                    position: row["position"],
                    duration: row["duration"],
                    pageIndex: row["page_index"] ?? 0,
                    updatedAt: row["updated_at"]
                )
                resumes[entry.talkId] = entry
            }

            let bookmarks = try Row.fetchAll(
                db,
                sql: "SELECT id, talk_id, position, page_index, note, created_at FROM bookmarks ORDER BY created_at DESC"
            ).map(Self.mapBookmark)

            let completedIDs = Set(try Int64.fetchAll(db, sql: "SELECT talk_id FROM completed_talks"))
            let meditations = try Row.fetchAll(
                db,
                sql: """
                SELECT id, duration_seconds, bell_interval_seconds, talk_id, completed_at
                FROM meditation_sessions
                ORDER BY completed_at DESC
                LIMIT 200
                """
            ).map(Self.mapMeditationSession)

            let queue: [Int64] = try Int64.fetchAll(
                db,
                sql: "SELECT talk_id FROM queue ORDER BY position ASC"
            )

            var downloads: [Int64: DownloadRecord] = [:]
            for row in try Row.fetchAll(
                db,
                sql: "SELECT talk_id, file_name, file_size, created_at FROM downloads"
            ) {
                let record = DownloadRecord(
                    talkId: row["talk_id"],
                    fileName: row["file_name"],
                    fileSize: row["file_size"],
                    createdAt: row["created_at"]
                )
                downloads[record.talkId] = record
            }

            let settings = Self.readSettings(db)
            let currentTalkId = Self.readCurrentTalkId(db)

            return UserStateSnapshot(
                favorites: favorites,
                history: history,
                resumes: resumes,
                bookmarks: bookmarks,
                queue: queue,
                downloads: downloads,
                settings: settings,
                currentTalkId: currentTalkId,
                completedTalkIDs: completedIDs,
                meditationSessions: meditations
            )
        }
    }

    // MARK: - Favorites

    @discardableResult
    public func toggleFavorite(talkId: Int64, now: Int64? = nil) async throws -> Bool {
        let timestamp = now ?? Self.unixNow()
        return try await dbWriter.write { db in
            let exists = try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS(SELECT 1 FROM favorites WHERE talk_id = ?)",
                arguments: [talkId]
            ) ?? false
            if exists {
                try db.execute(sql: "DELETE FROM favorites WHERE talk_id = ?", arguments: [talkId])
                try Self.markPending(db, kind: .favorite, key: "\(talkId)", isDeletion: true, at: timestamp)
                return false
            } else {
                try db.execute(
                    sql: "INSERT OR REPLACE INTO favorites (talk_id, added_at) VALUES (?, ?)",
                    arguments: [talkId, timestamp]
                )
                try Self.markPending(db, kind: .favorite, key: "\(talkId)", isDeletion: false, at: timestamp)
                return true
            }
        }
    }

    public func upsertFavorite(_ entry: FavoriteEntry, recordPendingSync: Bool = true) async throws {
        try await dbWriter.write { db in
            let existingAddedAt = try Int64.fetchOne(
                db,
                sql: "SELECT added_at FROM favorites WHERE talk_id = ?",
                arguments: [entry.talkId]
            )
            if let existingAddedAt, existingAddedAt >= entry.addedAt {
                return
            }
            try db.execute(
                sql: "INSERT OR REPLACE INTO favorites (talk_id, added_at) VALUES (?, ?)",
                arguments: [entry.talkId, entry.addedAt]
            )
            if recordPendingSync {
                try Self.markPending(db, kind: .favorite, key: "\(entry.talkId)", isDeletion: false, at: entry.addedAt)
            }
        }
    }

    public func deleteFavorite(talkId: Int64, recordPendingSync: Bool = false) async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM favorites WHERE talk_id = ?", arguments: [talkId])
            if recordPendingSync {
                try Self.markPending(db, kind: .favorite, key: "\(talkId)", isDeletion: true, at: now)
            }
        }
    }

    // MARK: - History

    public func recordHistory(talkId: Int64, playedAt: Int64? = nil, recordPendingSync: Bool = true) async throws {
        let timestamp = playedAt ?? Self.unixNow()
        try await dbWriter.write { db in
            let existing = try Int64.fetchOne(
                db,
                sql: "SELECT played_at FROM history WHERE talk_id = ?",
                arguments: [talkId]
            )
            if let existing, existing >= timestamp {
                return
            }
            try db.execute(
                sql: "INSERT OR REPLACE INTO history (talk_id, played_at) VALUES (?, ?)",
                arguments: [talkId, timestamp]
            )
            if recordPendingSync {
                try Self.markPending(db, kind: .history, key: "\(talkId)", isDeletion: false, at: timestamp)
            }
        }
    }

    public func deleteHistory(talkId: Int64, recordPendingSync: Bool = false) async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM history WHERE talk_id = ?", arguments: [talkId])
            if recordPendingSync {
                try Self.markPending(db, kind: .history, key: "\(talkId)", isDeletion: true, at: now)
            }
        }
    }

    public func clearHistory() async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            let ids = try Int64.fetchAll(db, sql: "SELECT talk_id FROM history")
            try db.execute(sql: "DELETE FROM history")
            for id in ids {
                try Self.markPending(db, kind: .history, key: "\(id)", isDeletion: true, at: now)
            }
        }
    }

    // MARK: - Resume

    public func saveResume(_ entry: ResumeEntry, recordPendingSync: Bool = true) async throws {
        try await dbWriter.write { db in
            if let existing = try Row.fetchOne(
                db,
                sql: "SELECT position, duration, page_index, updated_at FROM resume WHERE talk_id = ?",
                arguments: [entry.talkId]
            ) {
                let existingUpdated: Int64 = existing["updated_at"]
                let existingPos: Double = existing["position"]
                let existingPage: Int = existing["page_index"] ?? 0
                if !recordPendingSync {
                    if existingUpdated > entry.updatedAt { return }
                    if existingUpdated == entry.updatedAt && existingPos >= entry.position && existingPage >= entry.pageIndex {
                        return
                    }
                }
            }
            try db.execute(
                sql: "INSERT OR REPLACE INTO resume (talk_id, position, duration, page_index, updated_at) VALUES (?, ?, ?, ?, ?)",
                arguments: [entry.talkId, entry.position, entry.duration, entry.pageIndex, entry.updatedAt]
            )
            if recordPendingSync {
                try Self.markPending(db, kind: .resume, key: "\(entry.talkId)", isDeletion: false, at: entry.updatedAt)
            }
        }
    }

    public func clearResume(talkId: Int64, recordPendingSync: Bool = true) async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM resume WHERE talk_id = ?", arguments: [talkId])
            if recordPendingSync {
                try Self.markPending(db, kind: .resume, key: "\(talkId)", isDeletion: true, at: now)
            }
        }
    }

    // MARK: - Queue

    public func setQueue(_ talkIds: [Int64], recordPendingSync: Bool = true) async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM queue")
            for (index, talkId) in talkIds.enumerated() {
                try db.execute(
                    sql: "INSERT INTO queue (position, talk_id) VALUES (?, ?)",
                    arguments: [index, talkId]
                )
            }
            try Self.writeKV(db, key: "queue_updated_at", value: "\(now)")
            if recordPendingSync {
                try Self.markPending(db, kind: .queue, key: "primary", isDeletion: false, at: now)
            }
        }
    }

    public func mergeRemoteQueue(_ talkIds: [Int64], updatedAt: Int64) async throws {
        try await dbWriter.write { db in
            let localUpdated = Self.readKV(db, key: "queue_updated_at").flatMap(Int64.init) ?? 0
            guard updatedAt >= localUpdated else { return }
            try db.execute(sql: "DELETE FROM queue")
            for (index, talkId) in talkIds.enumerated() {
                try db.execute(
                    sql: "INSERT INTO queue (position, talk_id) VALUES (?, ?)",
                    arguments: [index, talkId]
                )
            }
            try Self.writeKV(db, key: "queue_updated_at", value: "\(updatedAt)")
        }
    }

    // MARK: - Local-Only Downloads (Never Synced)

    public func saveDownload(_ record: DownloadRecord) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: "INSERT OR REPLACE INTO downloads (talk_id, file_name, file_size, created_at) VALUES (?, ?, ?, ?)",
                arguments: [record.talkId, record.fileName, record.fileSize, record.createdAt]
            )
        }
    }

    public func deleteDownload(talkId: Int64) async throws {
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM downloads WHERE talk_id = ?", arguments: [talkId])
        }
    }

    // MARK: - Settings & UI State

    public func saveSettings(_ settings: PlaybackSettings, recordPendingSync: Bool = true) async throws {
        var mutable = settings
        mutable.sanitize()
        let sanitized = mutable
        let encoded = try String(data: JSONEncoder().encode(sanitized), encoding: .utf8) ?? "{}"
        try await dbWriter.write { db in
            if !recordPendingSync {
                let current = Self.readSettings(db)
                if current.updatedAt > sanitized.updatedAt {
                    return
                }
            }
            try Self.writeKV(db, key: "settings", value: encoded)
            if recordPendingSync {
                try Self.markPending(db, kind: .settings, key: "primary", isDeletion: false, at: sanitized.updatedAt)
            }
        }
    }

    public func setCurrentTalkId(_ talkId: Int64?) async throws {
        try await dbWriter.write { db in
            if let talkId {
                try Self.writeKV(db, key: "current_talk_id", value: "\(talkId)")
            } else {
                try db.execute(sql: "DELETE FROM kv_store WHERE key = 'current_talk_id'")
            }
        }
    }

    // MARK: - CloudKit Sync Engine Helpers

    public func pendingSyncChanges() async throws -> [PendingSyncChange] {
        try await dbWriter.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT record_kind, record_key, is_deletion, updated_at FROM sync_pending ORDER BY updated_at ASC"
            ).compactMap { row in
                guard let kindRaw: String = row["record_kind"],
                      let kind = SyncableRecordKind(rawValue: kindRaw) else {
                    return nil
                }
                return PendingSyncChange(
                    recordKind: kind,
                    recordKey: row["record_key"],
                    isDeletion: (row["is_deletion"] as Int) != 0,
                    updatedAt: row["updated_at"]
                )
            }
        }
    }

    public func clearPendingSyncChanges(_ changes: [(SyncableRecordKind, String)]) async throws {
        guard !changes.isEmpty else { return }
        try await dbWriter.write { db in
            for (kind, key) in changes {
                try db.execute(
                    sql: "DELETE FROM sync_pending WHERE record_kind = ? AND record_key = ?",
                    arguments: [kind.rawValue, key]
                )
            }
        }
    }

    public func loadSyncEngineStateData() async throws -> Data? {
        try await dbWriter.read { db in
            guard let base64 = Self.readKV(db, key: "ck_sync_engine_state") else { return nil }
            return Data(base64Encoded: base64)
        }
    }

    public func saveSyncEngineStateData(_ data: Data) async throws {
        let base64 = data.base64EncodedString()
        try await dbWriter.write { db in
            try Self.writeKV(db, key: "ck_sync_engine_state", value: base64)
        }
    }

    public func clearSyncEngineStateData() async throws {
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM kv_store WHERE key = 'ck_sync_engine_state'")
        }
    }

    public func queueUpdatedAt() async throws -> Int64 {
        try await dbWriter.read { db in
            Self.readKV(db, key: "queue_updated_at").flatMap(Int64.init) ?? 0
        }
    }

    // MARK: - Internal Helpers

    static func unixNow() -> Int64 {
        Int64(Date().timeIntervalSince1970)
    }

    static func markPending(
        _ db: Database,
        kind: SyncableRecordKind,
        key: String,
        isDeletion: Bool,
        at timestamp: Int64
    ) throws {
        try db.execute(
            sql: """
            INSERT OR REPLACE INTO sync_pending (record_kind, record_key, is_deletion, updated_at)
            VALUES (?, ?, ?, ?)
            """,
            arguments: [kind.rawValue, key, isDeletion ? 1 : 0, timestamp]
        )
    }

    static func readKV(_ db: Database, key: String) -> String? {
        try? String.fetchOne(db, sql: "SELECT value FROM kv_store WHERE key = ?", arguments: [key])
    }

    static func writeKV(_ db: Database, key: String, value: String) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO kv_store (key, value) VALUES (?, ?)",
            arguments: [key, value]
        )
    }

    static func readSettings(_ db: Database) -> PlaybackSettings {
        guard let raw = readKV(db, key: "settings"),
              let data = raw.data(using: .utf8),
              var decoded = try? JSONDecoder().decode(PlaybackSettings.self, from: data) else {
            return PlaybackSettings()
        }
        decoded.sanitize()
        return decoded
    }

    static func readCurrentTalkId(_ db: Database) -> Int64? {
        readKV(db, key: "current_talk_id").flatMap(Int64.init)
    }

    static func mapBookmark(_ row: Row) -> StudyBookmark {
        StudyBookmark(
            id: row["id"],
            talkId: row["talk_id"],
            position: row["position"],
            pageIndex: row["page_index"],
            note: row["note"] ?? "",
            createdAt: row["created_at"]
        )
    }

    static func mapMeditationSession(_ row: Row) -> MeditationSession {
        MeditationSession(
            id: row["id"],
            durationSeconds: row["duration_seconds"],
            bellIntervalSeconds: row["bell_interval_seconds"] ?? 0,
            talkId: row["talk_id"],
            completedAt: row["completed_at"]
        )
    }
}
