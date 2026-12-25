import CloudKit
import Foundation

/// Pure, testable helpers for archiving/hydrating `CKRecord` system fields
/// and evaluating LWW / furthest-progress conflict winners.
public enum CloudKitRecordCodec {
    public static func archiveSystemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    public static func hydrateRecord(
        recordType: String,
        recordID: CKRecord.ID,
        systemFieldsData: Data?
    ) -> CKRecord {
        if let systemFieldsData,
           let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: systemFieldsData) {
            unarchiver.requiresSecureCoding = true
            defer { unarchiver.finishDecoding() }
            if let hydrated = CKRecord(coder: unarchiver),
               hydrated.recordID == recordID,
               hydrated.recordType == recordType {
                return hydrated
            }
        }
        return CKRecord(recordType: recordType, recordID: recordID)
    }

    /// Returns `true` when the local record state is strictly newer (or equal timestamp with further progress)
    /// and should therefore be re-saved on top of the latest server record's change tag.
    public static func localWinsConflict(
        kind: SyncableRecordKind,
        key: String,
        serverRecord: CKRecord,
        store: UserStateStore
    ) async -> Bool {
        switch kind {
        case .favorite:
            guard let talkId = Int64(key),
                  let local = try? await store.favoriteEntry(talkId: talkId) else {
                return false
            }
            let serverAddedAt = (serverRecord["addedAt"] as? Int64) ?? 0
            return local.addedAt > serverAddedAt

        case .history:
            guard let talkId = Int64(key),
                  let local = try? await store.historyEntry(talkId: talkId) else {
                return false
            }
            let serverPlayedAt = (serverRecord["playedAt"] as? Int64) ?? 0
            return local.playedAt > serverPlayedAt

        case .resume:
            guard let talkId = Int64(key),
                  let local = try? await store.resumeEntry(talkId: talkId) else {
                return false
            }
            let serverUpdated = (serverRecord["updatedAt"] as? Int64) ?? 0
            let serverPos = (serverRecord["position"] as? Double) ?? 0
            let serverPage = (serverRecord["pageIndex"] as? Int64).map(Int.init) ?? 0
            if local.updatedAt != serverUpdated {
                return local.updatedAt > serverUpdated
            }
            return local.position > serverPos || local.pageIndex > serverPage

        case .bookmark:
            guard let local = try? await store.bookmark(id: key) else {
                return false
            }
            let serverCreated = (serverRecord["createdAt"] as? Int64) ?? 0
            return local.createdAt > serverCreated

        case .completed:
            guard let talkId = Int64(key),
                  let local = try? await store.completedEntry(talkId: talkId) else {
                return false
            }
            let serverCompleted = (serverRecord["completedAt"] as? Int64) ?? 0
            return local.completedAt > serverCompleted

        case .meditation:
            guard let local = try? await store.meditationSession(id: key) else {
                return false
            }
            let serverCompleted = (serverRecord["completedAt"] as? Int64) ?? 0
            return local.completedAt > serverCompleted

        case .queue:
            let localUpdated = (try? await store.queueUpdatedAt()) ?? 0
            let serverUpdated = (serverRecord["updatedAt"] as? Int64) ?? 0
            return localUpdated > serverUpdated

        case .settings:
            guard let snapshot = try? await store.snapshot() else { return false }
            let serverUpdated = (serverRecord["updatedAt"] as? Int64) ?? 0
            return snapshot.settings.updatedAt > serverUpdated
        }
    }

    public static func parseRecordName(_ name: String) -> (SyncableRecordKind, String)? {
        let parts = name.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              let kind = SyncableRecordKind(rawValue: String(parts[0])) else {
            return nil
        }
        return (kind, String(parts[1]))
    }
}
