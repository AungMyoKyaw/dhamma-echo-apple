import Foundation
import GRDB

public struct LegacyImportReport: Equatable, Sendable {
    public let favoritesImported: Int
    public let historyImported: Int
    public let resumesImported: Int
    public let queueImported: Int
    public let settingsImported: Bool

    public init(
        favoritesImported: Int,
        historyImported: Int,
        resumesImported: Int,
        queueImported: Int,
        settingsImported: Bool
    ) {
        self.favoritesImported = favoritesImported
        self.historyImported = historyImported
        self.resumesImported = resumesImported
        self.queueImported = queueImported
        self.settingsImported = settingsImported
    }
}

public enum LegacyImportError: Error, LocalizedError, Sendable {
    case unreadableSource
    case unrecognizedSchema

    public var errorDescription: String? {
        switch self {
        case .unreadableSource:
            "Could not read the selected SQLite database file."
        case .unrecognizedSchema:
            "The selected database does not look like a Dhamma Echo state.sqlite or user.db file."
        }
    }
}

/// Imports user state from a Rust/GPUI `state.sqlite` or legacy Tauri `user.db` strictly read-only
/// via an isolated temporary snapshot copy so the original file is never mutated.
public enum LegacyStateImporter {
    private struct LegacyRustSettings: Decodable {
        let playbackRate: Float?
        let browseLimit: Int?
        let theme: String?
        let volume: Float?
        let muted: Bool?
        let repeatMode: String?

        enum CodingKeys: String, CodingKey {
            case playbackRate = "playback_rate"
            case browseLimit = "browse_limit"
            case theme
            case volume
            case muted
            case repeatMode = "repeat_mode"
        }
    }

    private struct ExtractedLegacyData: Sendable {
        let favorites: [FavoriteEntry]
        let history: [HistoryEntry]
        let resumes: [ResumeEntry]
        let queue: [Int64]
        let settings: PlaybackSettings?
    }

    public static func importFromSnapshot(sourceURL: URL, into store: UserStateStore) async throws -> LegacyImportReport {
        let fm = FileManager.default
        guard fm.isReadableFile(atPath: sourceURL.path) else {
            throw LegacyImportError.unreadableSource
        }

        let tempDir = fm.temporaryDirectory.appendingPathComponent("dhamma-import-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let tempDB = tempDir.appendingPathComponent("snapshot.sqlite")
        try fm.copyItem(at: sourceURL, to: tempDB)

        for suffix in ["-wal", "-shm"] {
            let sidecar = URL(fileURLWithPath: sourceURL.path + suffix)
            if fm.fileExists(atPath: sidecar.path) {
                try? fm.copyItem(at: sidecar, to: URL(fileURLWithPath: tempDB.path + suffix))
            }
        }

        var config = Configuration()
        config.readonly = true
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA query_only = true")
        }
        let sourceQueue = try DatabaseQueue(path: tempDB.path, configuration: config)
        let extracted = try await sourceQueue.read(Self.extractLegacyData)

        for fav in extracted.favorites {
            try await store.upsertFavorite(fav, recordPendingSync: true)
        }
        for hist in extracted.history {
            try await store.recordHistory(talkId: hist.talkId, playedAt: hist.playedAt, recordPendingSync: true)
        }
        for res in extracted.resumes {
            try await store.saveResume(res, recordPendingSync: true)
        }
        if !extracted.queue.isEmpty {
            try await store.setQueue(extracted.queue, recordPendingSync: true)
        }
        if let settings = extracted.settings {
            try await store.saveSettings(settings, recordPendingSync: true)
        }

        return LegacyImportReport(
            favoritesImported: extracted.favorites.count,
            historyImported: extracted.history.count,
            resumesImported: extracted.resumes.count,
            queueImported: extracted.queue.count,
            settingsImported: extracted.settings != nil
        )
    }

    private static func extractLegacyData(_ db: Database) throws -> ExtractedLegacyData {
        let tables = Set(try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'"))
        guard tables.contains("favorites") || tables.contains("history") || tables.contains("resume") else {
            throw LegacyImportError.unrecognizedSchema
        }

        let now = Int64(Date().timeIntervalSince1970)
        var favorites: [FavoriteEntry] = []
        if tables.contains("favorites") {
            for row in try Row.fetchAll(db, sql: "SELECT talk_id, added_at FROM favorites") {
                if let talkId: Int64 = row["talk_id"] {
                    favorites.append(FavoriteEntry(talkId: talkId, addedAt: row["added_at"] ?? now))
                }
            }
        }

        var history: [HistoryEntry] = []
        if tables.contains("history") {
            for row in try Row.fetchAll(db, sql: "SELECT talk_id, played_at FROM history") {
                if let talkId: Int64 = row["talk_id"] {
                    history.append(HistoryEntry(talkId: talkId, playedAt: row["played_at"] ?? now))
                }
            }
        }

        var resumes: [ResumeEntry] = []
        if tables.contains("resume") {
            for row in try Row.fetchAll(db, sql: "SELECT talk_id, position, duration, updated_at FROM resume") {
                if let talkId: Int64 = row["talk_id"], let pos: Double = row["position"] {
                    resumes.append(
                        ResumeEntry(talkId: talkId, position: pos, duration: row["duration"] ?? 0, updatedAt: row["updated_at"] ?? now)
                    )
                }
            }
        }

        let queue: [Int64] = tables.contains("queue")
            ? try Int64.fetchAll(db, sql: "SELECT talk_id FROM queue ORDER BY position ASC")
            : []

        var importedSettings: PlaybackSettings?
        if tables.contains("meta"),
           let jsonStr = try String.fetchOne(db, sql: "SELECT value FROM meta WHERE key = 'settings'"),
           let data = jsonStr.data(using: .utf8),
           let legacy = try? JSONDecoder().decode(LegacyRustSettings.self, from: data) {
            importedSettings = PlaybackSettings(
                playbackRate: legacy.playbackRate ?? 1.0,
                browseLimit: legacy.browseLimit ?? 100,
                theme: legacy.theme.flatMap(ThemePreference.init(rawValue:)) ?? .system,
                volume: legacy.volume ?? 1.0,
                muted: legacy.muted ?? false,
                repeatMode: legacy.repeatMode.flatMap(RepeatMode.init(rawValue:)) ?? .off
            )
        }

        return ExtractedLegacyData(
            favorites: favorites,
            history: history,
            resumes: resumes,
            queue: queue,
            settings: importedSettings
        )
    }
}
