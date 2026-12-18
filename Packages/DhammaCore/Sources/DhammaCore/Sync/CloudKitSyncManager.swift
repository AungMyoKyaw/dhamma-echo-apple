import CloudKit
import Foundation
import Observation
#if os(macOS)
import Security
#endif

public enum CloudSyncStatus: Equatable, Sendable {
    case disabled
    case idle
    case syncing
    case synced(Date)
    case accountUnavailable
    case error(String)

    public var label: String {
        switch self {
        case .disabled: "Off (Local Only)"
        case .idle: "Ready"
        case .syncing: "Syncing with iCloud…"
        case let .synced(date):
            "Synced \(date.formatted(date: .omitted, time: .shortened))"
        case .accountUnavailable: "iCloud Unavailable (Local Only)"
        case let .error(message): "Sync paused: \(message)"
        }
    }
}

/// Private CloudKit synchronizer powered by Apple's `CKSyncEngine`.
/// Syncs favorites, history, resume positions, queue, and settings into the user's private
/// `DhammaUserState` zone with zero custom servers or accounts.
@MainActor
@Observable
public final class CloudKitSyncManager {
    public private(set) var status: CloudSyncStatus = .idle

    private let store: UserStateStore
    private let containerIdentifier: String
    private let zoneID = CKRecordZone.ID(zoneName: "DhammaUserState", ownerName: CKCurrentUserDefaultName)
    private var syncEngine: CKSyncEngine?
    private var delegateBox: SyncDelegateBridge?
    private var onRemoteStateChanged: (@MainActor () async -> Void)?

    public init(
        store: UserStateStore,
        containerIdentifier: String = AppIdentifiers.cloudKitContainerIdentifier,
        onRemoteStateChanged: (@MainActor () async -> Void)? = nil
    ) {
        self.store = store
        self.containerIdentifier = containerIdentifier
        self.onRemoteStateChanged = onRemoteStateChanged
    }

    public func setRemoteChangeHandler(_ handler: @escaping @MainActor () async -> Void) {
        self.onRemoteStateChanged = handler
    }

    #if DEBUG
    public func configureScenarioPreview(status: CloudSyncStatus) {
        self.syncEngine = nil
        self.delegateBox = nil
        self.status = status
    }
    #endif

    private static func hasCloudKitContainerEntitlement() -> Bool {
        #if targetEnvironment(simulator)
        return Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil
        #elseif os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(
            task,
            "com.apple.developer.icloud-container-identifiers" as CFString,
            nil
        )
        return (value as? [String])?.isEmpty == false
        #else
        return true
        #endif
    }

    public func configure(enabled: Bool) async {
        guard enabled else {
            syncEngine = nil
            delegateBox = nil
            status = .disabled
            return
        }

        guard Self.hasCloudKitContainerEntitlement() else {
            syncEngine = nil
            delegateBox = nil
            status = .accountUnavailable
            return
        }

        // Guard against unsigned / non-entitled environments (e.g. local CLI test hosts)
        let container = CKContainer(identifier: containerIdentifier)
        do {
            let accountStatus = try await container.accountStatus()
            guard accountStatus == .available else {
                syncEngine = nil
                status = .accountUnavailable
                return
            }
        } catch {
            syncEngine = nil
            status = .accountUnavailable
            return
        }

        if syncEngine != nil {
            await schedulePendingChanges()
            return
        }

        do {
            let savedData = try await store.loadSyncEngineStateData()
            let stateSerialization: CKSyncEngine.State.Serialization? = savedData.flatMap {
                try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
            }
            let bridge = SyncDelegateBridge(
                store: store,
                zoneID: zoneID,
                onStatusChange: { [weak self] newStatus in
                    self?.status = newStatus
                },
                onRemoteMerge: { [weak self] in
                    await self?.onRemoteStateChanged?()
                }
            )
            let config = CKSyncEngine.Configuration(
                database: container.privateCloudDatabase,
                stateSerialization: stateSerialization,
                delegate: bridge
            )
            let engine = CKSyncEngine(config)
            self.delegateBox = bridge
            self.syncEngine = engine
            self.status = .idle

            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
            await schedulePendingChanges()
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    public func schedulePendingChanges() async {
        guard let engine = syncEngine else { return }
        do {
            let pending = try await store.pendingSyncChanges()
            guard !pending.isEmpty else { return }

            let recordChanges: [CKSyncEngine.PendingRecordZoneChange] = pending.map { change in
                let recordID = CKRecord.ID(
                    recordName: "\(change.recordKind.rawValue):\(change.recordKey)",
                    zoneID: zoneID
                )
                return change.isDeletion ? .deleteRecord(recordID) : .saveRecord(recordID)
            }
            engine.state.add(pendingRecordZoneChanges: recordChanges)
            status = .syncing
            try await engine.sendChanges()
            status = .synced(Date())
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    public func syncNow() async {
        guard let engine = syncEngine else { return }
        status = .syncing
        do {
            try await engine.fetchChanges()
            await schedulePendingChanges()
            status = .synced(Date())
        } catch {
            status = .error(error.localizedDescription)
        }
    }
}

private final class SyncDelegateBridge: NSObject, CKSyncEngineDelegate, Sendable {
    private let store: UserStateStore
    private let zoneID: CKRecordZone.ID
    private let onStatusChange: @MainActor @Sendable (CloudSyncStatus) -> Void
    private let onRemoteMerge: @MainActor @Sendable () async -> Void

    init(
        store: UserStateStore,
        zoneID: CKRecordZone.ID,
        onStatusChange: @escaping @MainActor @Sendable (CloudSyncStatus) -> Void,
        onRemoteMerge: @escaping @MainActor @Sendable () async -> Void
    ) {
        self.store = store
        self.zoneID = zoneID
        self.onStatusChange = onStatusChange
        self.onRemoteMerge = onRemoteMerge
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case let .stateUpdate(update):
            if let data = try? JSONEncoder().encode(update.stateSerialization) {
                try? await store.saveSyncEngineStateData(data)
            }

        case let .accountChange(change):
            switch change.changeType {
            case .signIn:
                await MainActor.run { onStatusChange(.idle) }
            case .signOut, .switchAccounts:
                await MainActor.run { onStatusChange(.accountUnavailable) }
            @unknown default:
                break
            }

        case let .fetchedRecordZoneChanges(changes):
            await handleFetchedZoneChanges(changes)

        case let .sentRecordZoneChanges(sent):
            await handleSentZoneChanges(sent)

        case .willFetchChanges, .willSendChanges:
            await MainActor.run { onStatusChange(.syncing) }

        case .didFetchChanges, .didSendChanges:
            await MainActor.run { onStatusChange(.synced(Date())) }

        case .fetchedDatabaseChanges,
             .sentDatabaseChanges,
             .willFetchRecordZoneChanges,
             .didFetchRecordZoneChanges:
            break

        @unknown default:
            break
        }
    }

    private func handleFetchedZoneChanges(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) async {
        var mergedAny = false
        for modification in changes.modifications where await applyRemoteRecord(modification.record) {
            mergedAny = true
        }
        for deletion in changes.deletions where await applyRemoteDeletion(deletion.recordID) {
            mergedAny = true
        }
        if mergedAny {
            await onRemoteMerge()
        }
        await MainActor.run { onStatusChange(.synced(Date())) }
    }

    private func handleSentZoneChanges(_ sent: CKSyncEngine.Event.SentRecordZoneChanges) async {
        var cleared: [(SyncableRecordKind, String)] = []
        for saved in sent.savedRecords {
            if let parsed = parseRecordName(saved.recordID.recordName) {
                cleared.append(parsed)
            }
        }
        for deletedID in sent.deletedRecordIDs {
            if let parsed = parseRecordName(deletedID.recordName) {
                cleared.append(parsed)
            }
        }
        try? await store.clearPendingSyncChanges(cleared)

        var mergedConflict = false
        for failed in sent.failedRecordSaves
        where failed.error.code == .serverRecordChanged {
            if let serverRecord = failed.error.serverRecord,
               await applyRemoteRecord(serverRecord) {
                mergedConflict = true
            }
        }
        if mergedConflict {
            await onRemoteMerge()
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !changes.isEmpty else { return nil }

        guard let snapshot = try? await store.snapshot() else { return nil }
        let queueUpdatedAt = (try? await store.queueUpdatedAt()) ?? 0

        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { recordID in
            self.makeRecord(recordID: recordID, snapshot: snapshot, queueUpdatedAt: queueUpdatedAt)
        }
    }

    private func makeRecord(
        recordID: CKRecord.ID,
        snapshot: UserStateSnapshot,
        queueUpdatedAt: Int64
    ) -> CKRecord? {
        guard let (kind, key) = parseRecordName(recordID.recordName) else { return nil }

        switch kind {
        case .favorite:
            guard let talkId = Int64(key),
                  let entry = snapshot.favorites.first(where: { $0.talkId == talkId }) else {
                return nil
            }
            let record = CKRecord(recordType: kind.rawValue, recordID: recordID)
            record["talkId"] = entry.talkId as CKRecordValue
            record["addedAt"] = entry.addedAt as CKRecordValue
            return record

        case .history:
            guard let talkId = Int64(key),
                  let entry = snapshot.history.first(where: { $0.talkId == talkId }) else {
                return nil
            }
            let record = CKRecord(recordType: kind.rawValue, recordID: recordID)
            record["talkId"] = entry.talkId as CKRecordValue
            record["playedAt"] = entry.playedAt as CKRecordValue
            return record

        case .resume:
            guard let talkId = Int64(key),
                  let entry = snapshot.resumes[talkId] else {
                return nil
            }
            let record = CKRecord(recordType: kind.rawValue, recordID: recordID)
            record["talkId"] = entry.talkId as CKRecordValue
            record["position"] = entry.position as CKRecordValue
            record["duration"] = entry.duration as CKRecordValue
            record["updatedAt"] = entry.updatedAt as CKRecordValue
            return record

        case .queue:
            let record = CKRecord(recordType: kind.rawValue, recordID: recordID)
            record["talkIds"] = snapshot.queue as CKRecordValue
            record["updatedAt"] = queueUpdatedAt as CKRecordValue
            return record

        case .settings:
            guard let data = try? JSONEncoder().encode(snapshot.settings),
                  let json = String(data: data, encoding: .utf8) else {
                return nil
            }
            let record = CKRecord(recordType: kind.rawValue, recordID: recordID)
            record["payload"] = json as CKRecordValue
            record["updatedAt"] = snapshot.settings.updatedAt as CKRecordValue
            return record
        }
    }

    private func applyRemoteRecord(_ record: CKRecord) async -> Bool {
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
                try await store.saveResume(
                    ResumeEntry(talkId: talkId, position: position, duration: duration, updatedAt: updatedAt),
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

    private func applyRemoteDeletion(_ recordID: CKRecord.ID) async -> Bool {
        guard let (kind, key) = parseRecordName(recordID.recordName) else { return false }
        do {
            switch kind {
            case .favorite:
                if let talkId = Int64(key) {
                    try await store.deleteFavorite(talkId: talkId, recordPendingSync: false)
                    return true
                }
            case .resume:
                if let talkId = Int64(key) {
                    try await store.clearResume(talkId: talkId, recordPendingSync: false)
                    return true
                }
            case .history, .queue, .settings:
                return false
            }
        } catch {
            return false
        }
        return false
    }

    private func parseRecordName(_ name: String) -> (SyncableRecordKind, String)? {
        let parts = name.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              let kind = SyncableRecordKind(rawValue: String(parts[0])) else {
            return nil
        }
        return (kind, String(parts[1]))
    }
}
