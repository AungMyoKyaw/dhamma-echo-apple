import CloudKit
import Foundation
import Testing
@testable import DhammaCore

@Suite("CloudKitSync")
struct CloudKitSyncTests {
    @Test("CKRecord system fields archive and hydrate round-trip preserving record identity")
    func systemFieldsRoundTrip() {
        let zoneID = CKRecordZone.ID(zoneName: "DhammaUserState", ownerName: CKCurrentUserDefaultName)
        let recordID = CKRecord.ID(recordName: "Resume:7283", zoneID: zoneID)
        let original = CKRecord(recordType: "Resume", recordID: recordID)
        let archived = CloudKitRecordCodec.archiveSystemFields(of: original)
        #expect(!archived.isEmpty)

        let hydrated = CloudKitRecordCodec.hydrateRecord(
            recordType: "Resume",
            recordID: recordID,
            systemFieldsData: archived
        )
        #expect(hydrated.recordID == recordID)
        #expect(hydrated.recordType == "Resume")
    }

    @Test("Hydrate falls back to fresh CKRecord when stored system fields are corrupt")
    func hydrateCorruptFallback() {
        let zoneID = CKRecordZone.ID(zoneName: "DhammaUserState", ownerName: CKCurrentUserDefaultName)
        let recordID = CKRecord.ID(recordName: "Favorite:42", zoneID: zoneID)
        let hydrated = CloudKitRecordCodec.hydrateRecord(
            recordType: "Favorite",
            recordID: recordID,
            systemFieldsData: Data("not-valid-archive".utf8)
        )
        #expect(hydrated.recordID == recordID)
        #expect(hydrated.recordType == "Favorite")
    }

    @Test("LWW and furthest-progress conflict resolver picks winning side accurately")
    func conflictResolution() async throws {
        let store = try UserStateStore(inMemory: true)
        let zoneID = CKRecordZone.ID(zoneName: "DhammaUserState", ownerName: CKCurrentUserDefaultName)
        let recordID = CKRecord.ID(recordName: "Resume:100", zoneID: zoneID)

        try await store.saveResume(ResumeEntry(talkId: 100, position: 500, duration: 1200, pageIndex: 0, updatedAt: 2_000))

        // Older server timestamp -> local wins
        let olderServer = CKRecord(recordType: "Resume", recordID: recordID)
        olderServer["updatedAt"] = Int64(1_500) as CKRecordValue
        olderServer["position"] = Double(900) as CKRecordValue
        #expect(await CloudKitRecordCodec.localWinsConflict(kind: .resume, key: "100", serverRecord: olderServer, store: store))

        // Newer server timestamp -> server wins
        let newerServer = CKRecord(recordType: "Resume", recordID: recordID)
        newerServer["updatedAt"] = Int64(2_500) as CKRecordValue
        newerServer["position"] = Double(100) as CKRecordValue
        #expect(await !CloudKitRecordCodec.localWinsConflict(kind: .resume, key: "100", serverRecord: newerServer, store: store))

        // Same timestamp, local further ahead -> local wins
        let tieServer = CKRecord(recordType: "Resume", recordID: recordID)
        tieServer["updatedAt"] = Int64(2_000) as CKRecordValue
        tieServer["position"] = Double(250) as CKRecordValue
        #expect(await CloudKitRecordCodec.localWinsConflict(kind: .resume, key: "100", serverRecord: tieServer, store: store))
    }

    @Test("Direct history lookup works beyond the 200-item snapshot cap and zone reset re-enqueues all records")
    func uncappedHistoryAndZoneReset() async throws {
        let store = try UserStateStore(inMemory: true)
        for idx in 1...250 {
            try await store.recordHistory(talkId: Int64(idx), playedAt: Int64(10_000 + idx))
        }
        let snapshot = try await store.snapshot()
        #expect(snapshot.history.count == 200)

        let oldest = try await store.historyEntry(talkId: 1)
        #expect(oldest?.talkId == 1)

        try await store.saveRecordSystemFields(Data([1, 2, 3]), kind: .history, key: "1")
        #expect(try await store.loadRecordSystemFields(kind: .history, key: "1") == Data([1, 2, 3]))

        try await store.clearAllRecordSystemFields()
        #expect(try await store.loadRecordSystemFields(kind: .history, key: "1") == nil)

        let pending = try await store.pendingSyncChanges()
        try await store.clearPendingSyncChanges(pending.map { ($0.recordKind, $0.recordKey) })
        #expect(try await store.pendingSyncChanges().isEmpty)

        try await store.enqueueAllLocalRecordsForSync()
        let requeued = try await store.pendingSyncChanges()
        #expect(requeued.count == 250)
    }
}
