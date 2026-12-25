import Foundation
import GRDB

/// Completion tracking and meditation sitting log persistence on `UserStateStore`.
public extension UserStateStore {
    // MARK: - Completed Talks

    func completedEntry(talkId: Int64) async throws -> CompletedTalkEntry? {
        try await dbWriter.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT talk_id, completed_at FROM completed_talks WHERE talk_id = ?",
                arguments: [talkId]
            ) else {
                return nil
            }
            return CompletedTalkEntry(talkId: row["talk_id"], completedAt: row["completed_at"])
        }
    }

    func markTalkCompleted(talkId: Int64, completedAt: Int64? = nil, recordPendingSync: Bool = true) async throws {
        let timestamp = completedAt ?? Self.unixNow()
        try await dbWriter.write { db in
            if !recordPendingSync,
               let existing = try Int64.fetchOne(
                   db,
                   sql: "SELECT completed_at FROM completed_talks WHERE talk_id = ?",
                   arguments: [talkId]
               ),
               existing >= timestamp {
                return
            }
            try db.execute(
                sql: "INSERT OR REPLACE INTO completed_talks (talk_id, completed_at) VALUES (?, ?)",
                arguments: [talkId, timestamp]
            )
            if recordPendingSync {
                try Self.markPending(db, kind: .completed, key: "\(talkId)", isDeletion: false, at: timestamp)
            }
        }
    }

    func clearTalkCompleted(talkId: Int64, recordPendingSync: Bool = true) async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM completed_talks WHERE talk_id = ?", arguments: [talkId])
            if recordPendingSync {
                try Self.markPending(db, kind: .completed, key: "\(talkId)", isDeletion: true, at: now)
            }
        }
    }

    @discardableResult
    func toggleTalkCompleted(talkId: Int64, now: Int64? = nil) async throws -> Bool {
        let timestamp = now ?? Self.unixNow()
        return try await dbWriter.write { db in
            let exists = try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS(SELECT 1 FROM completed_talks WHERE talk_id = ?)",
                arguments: [talkId]
            ) ?? false
            if exists {
                try db.execute(sql: "DELETE FROM completed_talks WHERE talk_id = ?", arguments: [talkId])
                try Self.markPending(db, kind: .completed, key: "\(talkId)", isDeletion: true, at: timestamp)
                return false
            }
            try db.execute(
                sql: "INSERT OR REPLACE INTO completed_talks (talk_id, completed_at) VALUES (?, ?)",
                arguments: [talkId, timestamp]
            )
            try Self.markPending(db, kind: .completed, key: "\(talkId)", isDeletion: false, at: timestamp)
            return true
        }
    }

    // MARK: - Meditation Sitting Log

    func meditationSession(id: String) async throws -> MeditationSession? {
        try await dbWriter.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: """
                SELECT id, duration_seconds, bell_interval_seconds, talk_id, completed_at
                FROM meditation_sessions
                WHERE id = ?
                """,
                arguments: [id]
            ) else {
                return nil
            }
            return Self.mapMeditationSession(row)
        }
    }

    func saveMeditationSession(_ session: MeditationSession, recordPendingSync: Bool = true) async throws {
        try await dbWriter.write { db in
            if !recordPendingSync,
               let existing = try Int64.fetchOne(
                   db,
                   sql: "SELECT completed_at FROM meditation_sessions WHERE id = ?",
                   arguments: [session.id]
               ),
               existing >= session.completedAt {
                return
            }
            try db.execute(
                sql: """
                INSERT OR REPLACE INTO meditation_sessions
                (id, duration_seconds, bell_interval_seconds, talk_id, completed_at)
                VALUES (?, ?, ?, ?, ?)
                """,
                arguments: [
                    session.id,
                    session.durationSeconds,
                    session.bellIntervalSeconds,
                    session.talkId,
                    session.completedAt,
                ]
            )
            if recordPendingSync {
                try Self.markPending(db, kind: .meditation, key: session.id, isDeletion: false, at: session.completedAt)
            }
        }
    }

    func deleteMeditationSession(id: String, recordPendingSync: Bool = true) async throws {
        let now = Self.unixNow()
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM meditation_sessions WHERE id = ?", arguments: [id])
            if recordPendingSync {
                try Self.markPending(db, kind: .meditation, key: id, isDeletion: true, at: now)
            }
        }
    }
}
