import Foundation
import GRDB

/// Extensions on `UserStateStore` for direct single-record lookups, study bookmarks,
/// and archived CloudKit system-field metadata used by `CKSyncEngine`.
public extension UserStateStore {
    // MARK: - Direct Record Lookups (Uncapped)

    func favoriteEntry(talkId: Int64) async throws -> FavoriteEntry? {
        try await dbWriter.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT talk_id, added_at FROM favorites WHERE talk_id = ?",
                arguments: [talkId]
            ) else {
                return nil
            }
            return FavoriteEntry(talkId: row["talk_id"], addedAt: row["added_at"])
        }
    }

    func historyEntry(talkId: Int64) async throws -> HistoryEntry? {
        try await dbWriter.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT talk_id, played_at FROM history WHERE talk_id = ?",
                arguments: [talkId]
            ) else {
                return nil
            }
            return HistoryEntry(talkId: row["talk_id"], playedAt: row["played_at"])
        }
    }

    func resumeEntry(talkId: Int64) async throws -> ResumeEntry? {
        try await dbWriter.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT talk_id, position, duration, page_index, updated_at FROM resume WHERE talk_id = ?",
                arguments: [talkId]
            ) else {
                return nil
            }
            return ResumeEntry(
                talkId: row["talk_id"],
                position: row["position"],
                duration: row["duration"],
                pageIndex: row["page_index"] ?? 0,
                updatedAt: row["updated_at"]
            )
        }
    }

    // MARK: - Study Bookmarks

    func bookmark(id: String) async throws -> StudyBookmark? {
        try await dbWriter.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT id, talk_id, position, page_index, note, created_at FROM bookmarks WHERE id = ?",
                arguments: [id]
            ) else {
                return nil
            }
            return StudyBookmark(
                id: row["id"],
                talkId: row["talk_id"],
                position: row["position"],
                pageIndex: row["page_index"],
                note: row["note"] ?? "",
                createdAt: row["created_at"]
            )
        }
    }

    func bookmarks(forTalkId talkId: Int64) async throws -> [StudyBookmark] {
        try await dbWriter.read { db in
            try Row.fetchAll(
                db,
                sql: """
                SELECT id, talk_id, position, page_index, note, created_at
                FROM bookmarks
                WHERE talk_id = ?
                ORDER BY position ASC, COALESCE(page_index, 0) ASC, created_at DESC
                """,
                arguments: [talkId]
            ).map { row in
                StudyBookmark(
                    id: row["id"],
                    talkId: row["talk_id"],
                    position: row["position"],
                    pageIndex: row["page_index"],
                    note: row["note"] ?? "",
                    createdAt: row["created_at"]
                )
            }
        }
    }

    func allBookmarks() async throws -> [StudyBookmark] {
        try await dbWriter.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT id, talk_id, position, page_index, note, created_at FROM bookmarks ORDER BY created_at DESC"
            ).map { row in
                StudyBookmark(
                    id: row["id"],
                    talkId: row["talk_id"],
                    position: row["position"],
                    pageIndex: row["page_index"],
                    note: row["note"] ?? "",
                    createdAt: row["created_at"]
                )
            }
        }
    }

    func saveBookmark(_ bookmark: StudyBookmark, recordPendingSync: Bool = true) async throws {
        try await dbWriter.write { db in
            if !recordPendingSync,
               let existingCreatedAt = try Int64.fetchOne(
                   db,
                   sql: "SELECT created_at FROM bookmarks WHERE id = ?",
                   arguments: [bookmark.id]
               ),
               existingCreatedAt > bookmark.createdAt {
                return
            }
            try db.execute(
                sql: """
                INSERT OR REPLACE INTO bookmarks (id, talk_id, position, page_index, note, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    bookmark.id,
                    bookmark.talkId,
                    bookmark.position,
                    bookmark.pageIndex,
                    bookmark.note,
                    bookmark.createdAt,
                ]
            )
            if recordPendingSync {
                try Self.markPending(db, kind: .bookmark, key: bookmark.id, isDeletion: false, at: bookmark.createdAt)
            }
        }
    }

    func deleteBookmark(id: String, recordPendingSync: Bool = true) async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM bookmarks WHERE id = ?", arguments: [id])
            if recordPendingSync {
                try Self.markPending(db, kind: .bookmark, key: id, isDeletion: true, at: now)
            }
        }
    }

    // MARK: - CloudKit Record System Fields Metadata

    func loadRecordSystemFields(kind: SyncableRecordKind, key: String) async throws -> Data? {
        try await dbWriter.read { db in
            try Data.fetchOne(
                db,
                sql: "SELECT system_fields FROM sync_record_metadata WHERE record_kind = ? AND record_key = ?",
                arguments: [kind.rawValue, key]
            )
        }
    }

    func saveRecordSystemFields(_ data: Data, kind: SyncableRecordKind, key: String) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT OR REPLACE INTO sync_record_metadata (record_kind, record_key, system_fields)
                VALUES (?, ?, ?)
                """,
                arguments: [kind.rawValue, key, data]
            )
        }
    }

    func deleteRecordSystemFields(kind: SyncableRecordKind, key: String) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: "DELETE FROM sync_record_metadata WHERE record_kind = ? AND record_key = ?",
                arguments: [kind.rawValue, key]
            )
        }
    }

    func clearAllRecordSystemFields() async throws {
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM sync_record_metadata")
        }
    }

    /// Re-enqueues all current local records into `sync_pending` after a zone recreation or wipe.
    func enqueueAllLocalRecordsForSync() async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            for row in try Row.fetchAll(db, sql: "SELECT talk_id, added_at FROM favorites") {
                let id: Int64 = row["talk_id"]
                let ts: Int64 = row["added_at"]
                try Self.markPending(db, kind: .favorite, key: "\(id)", isDeletion: false, at: ts)
            }
            for row in try Row.fetchAll(db, sql: "SELECT talk_id, played_at FROM history") {
                let id: Int64 = row["talk_id"]
                let ts: Int64 = row["played_at"]
                try Self.markPending(db, kind: .history, key: "\(id)", isDeletion: false, at: ts)
            }
            for row in try Row.fetchAll(db, sql: "SELECT talk_id, updated_at FROM resume") {
                let id: Int64 = row["talk_id"]
                let ts: Int64 = row["updated_at"]
                try Self.markPending(db, kind: .resume, key: "\(id)", isDeletion: false, at: ts)
            }
            for row in try Row.fetchAll(db, sql: "SELECT id, created_at FROM bookmarks") {
                let id: String = row["id"]
                let ts: Int64 = row["created_at"]
                try Self.markPending(db, kind: .bookmark, key: id, isDeletion: false, at: ts)
            }
            let queueCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM queue") ?? 0
            if queueCount > 0 {
                let queueTs = Self.readKV(db, key: "queue_updated_at").flatMap(Int64.init) ?? now
                try Self.markPending(db, kind: .queue, key: "primary", isDeletion: false, at: queueTs)
            }
            if Self.readKV(db, key: "settings") != nil {
                let settings = Self.readSettings(db)
                try Self.markPending(db, kind: .settings, key: "primary", isDeletion: false, at: settings.updatedAt)
            }
        }
    }
}
