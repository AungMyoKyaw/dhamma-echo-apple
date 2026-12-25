import CloudKit
import Foundation

/// Builds hydrated `CKRecord` instances and applies remote CloudKit records/deletions to `UserStateStore`.
enum CloudKitRecordMapper {
    static func makeRecord(
        recordID: CKRecord.ID,
        kind: SyncableRecordKind,
        key: String,
        store: UserStateStore,
        snapshot: UserStateSnapshot
    ) async -> CKRecord? {
        let systemFieldsData = try? await store.loadRecordSystemFields(kind: kind, key: key)
        switch kind {
        case .favorite, .history, .resume:
            return await makeCorePlaybackRecord(
                recordID: recordID, kind: kind, key: key, store: store, systemFieldsData: systemFieldsData
            )
        case .bookmark, .completed, .meditation:
            return await makeStudyRecord(
                recordID: recordID, kind: kind, key: key, store: store, systemFieldsData: systemFieldsData
            )
        case .queue:
            let queueUpdatedAt = (try? await store.queueUpdatedAt()) ?? 0
            let record = CloudKitRecordCodec.hydrateRecord(
                recordType: kind.rawValue, recordID: recordID, systemFieldsData: systemFieldsData
            )
            record["talkIds"] = snapshot.queue as CKRecordValue
            record["updatedAt"] = queueUpdatedAt as CKRecordValue
            return record
        case .settings:
            guard let data = try? JSONEncoder().encode(snapshot.settings),
                  let json = String(data: data, encoding: .utf8) else {
                return nil
            }
            let record = CloudKitRecordCodec.hydrateRecord(
                recordType: kind.rawValue, recordID: recordID, systemFieldsData: systemFieldsData
            )
            record["payload"] = json as CKRecordValue
            record["updatedAt"] = snapshot.settings.updatedAt as CKRecordValue
            return record
        }
    }

    private static func makeCorePlaybackRecord(
        recordID: CKRecord.ID,
        kind: SyncableRecordKind,
        key: String,
        store: UserStateStore,
        systemFieldsData: Data?
    ) async -> CKRecord? {
        switch kind {
        case .favorite:
            guard let talkId = Int64(key), let entry = try? await store.favoriteEntry(talkId: talkId) else { return nil }
            let record = CloudKitRecordCodec.hydrateRecord(
                recordType: kind.rawValue, recordID: recordID, systemFieldsData: systemFieldsData
            )
            record["talkId"] = entry.talkId as CKRecordValue
            record["addedAt"] = entry.addedAt as CKRecordValue
            return record
        case .history:
            guard let talkId = Int64(key), let entry = try? await store.historyEntry(talkId: talkId) else { return nil }
            let record = CloudKitRecordCodec.hydrateRecord(
                recordType: kind.rawValue, recordID: recordID, systemFieldsData: systemFieldsData
            )
            record["talkId"] = entry.talkId as CKRecordValue
            record["playedAt"] = entry.playedAt as CKRecordValue
            return record
        case .resume:
            guard let talkId = Int64(key), let entry = try? await store.resumeEntry(talkId: talkId) else { return nil }
            let record = CloudKitRecordCodec.hydrateRecord(
                recordType: kind.rawValue, recordID: recordID, systemFieldsData: systemFieldsData
            )
            record["talkId"] = entry.talkId as CKRecordValue
            record["position"] = entry.position as CKRecordValue
            record["duration"] = entry.duration as CKRecordValue
            record["pageIndex"] = Int64(entry.pageIndex) as CKRecordValue
            record["updatedAt"] = entry.updatedAt as CKRecordValue
            return record
        default:
            return nil
        }
    }

    private static func makeStudyRecord(
        recordID: CKRecord.ID,
        kind: SyncableRecordKind,
        key: String,
        store: UserStateStore,
        systemFieldsData: Data?
    ) async -> CKRecord? {
        switch kind {
        case .bookmark:
            guard let bookmark = try? await store.bookmark(id: key) else { return nil }
            let record = CloudKitRecordCodec.hydrateRecord(
                recordType: kind.rawValue, recordID: recordID, systemFieldsData: systemFieldsData
            )
            record["id"] = bookmark.id as CKRecordValue
            record["talkId"] = bookmark.talkId as CKRecordValue
            record["position"] = bookmark.position as CKRecordValue
            record["pageIndex"] = bookmark.pageIndex.map { Int64($0) as CKRecordValue }
            record["note"] = bookmark.note as CKRecordValue
            record["createdAt"] = bookmark.createdAt as CKRecordValue
            return record
        case .completed:
            guard let talkId = Int64(key), let entry = try? await store.completedEntry(talkId: talkId) else { return nil }
            let record = CloudKitRecordCodec.hydrateRecord(
                recordType: kind.rawValue, recordID: recordID, systemFieldsData: systemFieldsData
            )
            record["talkId"] = entry.talkId as CKRecordValue
            record["completedAt"] = entry.completedAt as CKRecordValue
            return record
        case .meditation:
            guard let session = try? await store.meditationSession(id: key) else { return nil }
            let record = CloudKitRecordCodec.hydrateRecord(
                recordType: kind.rawValue, recordID: recordID, systemFieldsData: systemFieldsData
            )
            record["id"] = session.id as CKRecordValue
            record["durationSeconds"] = Int64(session.durationSeconds) as CKRecordValue
            record["bellIntervalSeconds"] = Int64(session.bellIntervalSeconds) as CKRecordValue
            record["talkId"] = session.talkId.map { $0 as CKRecordValue }
            record["completedAt"] = session.completedAt as CKRecordValue
            return record
        default:
            return nil
        }
    }

    static func applyRemoteRecord(_ record: CKRecord, to store: UserStateStore) async -> Bool {
        guard let kind = SyncableRecordKind(rawValue: record.recordType) else { return false }
        do {
            switch kind {
            case .favorite:
                guard let talkId = record["talkId"] as? Int64,
                      let addedAt = record["addedAt"] as? Int64 else { return false }
                try await store.upsertFavorite(FavoriteEntry(talkId: talkId, addedAt: addedAt), recordPendingSync: false)
                return true

            case .history:
                guard let talkId = record["talkId"] as? Int64,
                      let playedAt = record["playedAt"] as? Int64 else { return false }
                try await store.recordHistory(talkId: talkId, playedAt: playedAt, recordPendingSync: false)
                return true

            case .resume:
                guard let talkId = record["talkId"] as? Int64,
                      let position = record["position"] as? Double,
                      let duration = record["duration"] as? Double,
                      let updatedAt = record["updatedAt"] as? Int64 else { return false }
                let pageIndex = (record["pageIndex"] as? Int64).map(Int.init) ?? 0
                try await store.saveResume(
                    ResumeEntry(talkId: talkId, position: position, duration: duration, pageIndex: pageIndex, updatedAt: updatedAt),
                    recordPendingSync: false
                )
                return true

            case .bookmark:
                guard let id = record["id"] as? String,
                      let talkId = record["talkId"] as? Int64,
                      let createdAt = record["createdAt"] as? Int64 else { return false }
                let position = (record["position"] as? Double) ?? 0
                let pageIndex = (record["pageIndex"] as? Int64).map(Int.init)
                let note = (record["note"] as? String) ?? ""
                try await store.saveBookmark(
                    StudyBookmark(id: id, talkId: talkId, position: position, pageIndex: pageIndex, note: note, createdAt: createdAt),
                    recordPendingSync: false
                )
                return true

            case .completed:
                guard let talkId = record["talkId"] as? Int64,
                      let completedAt = record["completedAt"] as? Int64 else { return false }
                try await store.markTalkCompleted(talkId: talkId, completedAt: completedAt, recordPendingSync: false)
                return true

            case .meditation:
                guard let id = record["id"] as? String,
                      let duration = record["durationSeconds"] as? Int64,
                      let completedAt = record["completedAt"] as? Int64 else { return false }
                let interval = (record["bellIntervalSeconds"] as? Int64).map(Int.init) ?? 0
                let talkId = record["talkId"] as? Int64
                try await store.saveMeditationSession(
                    MeditationSession(
                        id: id,
                        durationSeconds: Int(duration),
                        bellIntervalSeconds: interval,
                        talkId: talkId,
                        completedAt: completedAt
                    ),
                    recordPendingSync: false
                )
                return true

            case .queue:
                let talkIds = (record["talkIds"] as? [Int64]) ?? []
                let updatedAt = (record["updatedAt"] as? Int64) ?? 0
                try await store.mergeRemoteQueue(talkIds, updatedAt: updatedAt)
                return true

            case .settings:
                guard let json = record["payload"] as? String,
                      let data = json.data(using: .utf8),
                      let decoded = try? JSONDecoder().decode(PlaybackSettings.self, from: data) else {
                    return false
                }
                try await store.saveSettings(decoded, recordPendingSync: false)
                return true
            }
        } catch {
            return false
        }
    }

    static func applyRemoteDeletion(_ recordID: CKRecord.ID, to store: UserStateStore) async -> Bool {
        guard let (kind, key) = CloudKitRecordCodec.parseRecordName(recordID.recordName) else { return false }
        do {
            switch kind {
            case .favorite:
                if let talkId = Int64(key) {
                    try await store.deleteFavorite(talkId: talkId, recordPendingSync: false)
                    return true
                }
            case .history:
                if let talkId = Int64(key) {
                    try await store.deleteHistory(talkId: talkId, recordPendingSync: false)
                    return true
                }
            case .resume:
                if let talkId = Int64(key) {
                    try await store.clearResume(talkId: talkId, recordPendingSync: false)
                    return true
                }
            case .bookmark:
                try await store.deleteBookmark(id: key, recordPendingSync: false)
                return true
            case .completed:
                if let talkId = Int64(key) {
                    try await store.clearTalkCompleted(talkId: talkId, recordPendingSync: false)
                    return true
                }
            case .meditation:
                try await store.deleteMeditationSession(id: key, recordPendingSync: false)
                return true
            case .queue, .settings:
                return false
            }
        } catch {
            return false
        }
        return false
    }
}
