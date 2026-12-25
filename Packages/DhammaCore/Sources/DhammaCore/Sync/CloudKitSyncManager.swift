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

    public func label(for locale: Locale) -> String {
        switch self {
        case .disabled: DhammaLocalization.text("Off (Local Only)", my: "ပိတ်ထားသည် (စက်ထဲတွင်သာ)", locale: locale)
        case .idle: DhammaLocalization.text("Ready", my: "အသင့်ဖြစ်ပြီ", locale: locale)
        case .syncing: DhammaLocalization.text("Syncing with iCloud…", my: "iCloud နှင့် ချိတ်ဆက်နေသည်…", locale: locale)
        case let .synced(date):
            DhammaLocalization.formatSyncedTime(date, locale: locale)
        case .accountUnavailable:
            DhammaLocalization.text("iCloud Unavailable (Local Only)", my: "iCloud မရနိုင်ပါ (စက်ထဲတွင်သာ)", locale: locale)
        case let .error(message):
            DhammaLocalization.formatSyncError(message, locale: locale)
        }
    }

    public var label: String {
        label(for: .autoupdatingCurrent)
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
                },
                onAccountRebootstrap: { [weak self] resetState in
                    guard let self else { return }
                    if resetState {
                        try? await self.store.clearAllRecordSystemFields()
                        try? await self.store.clearSyncEngineStateData()
                        try? await self.store.enqueueAllLocalRecordsForSync()
                    }
                    self.syncEngine = nil
                    self.delegateBox = nil
                    await self.configure(enabled: true)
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
    private let onAccountRebootstrap: @MainActor @Sendable (Bool) async -> Void

    init(
        store: UserStateStore,
        zoneID: CKRecordZone.ID,
        onStatusChange: @escaping @MainActor @Sendable (CloudSyncStatus) -> Void,
        onRemoteMerge: @escaping @MainActor @Sendable () async -> Void,
        onAccountRebootstrap: @escaping @MainActor @Sendable (Bool) async -> Void
    ) {
        self.store = store
        self.zoneID = zoneID
        self.onStatusChange = onStatusChange
        self.onRemoteMerge = onRemoteMerge
        self.onAccountRebootstrap = onAccountRebootstrap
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
                await onAccountRebootstrap(false)
            case .signOut:
                await MainActor.run { onStatusChange(.accountUnavailable) }
            case .switchAccounts:
                await MainActor.run { onStatusChange(.idle) }
                await onAccountRebootstrap(true)
            @unknown default:
                break
            }

        case let .fetchedDatabaseChanges(changes):
            await handleFetchedDatabaseChanges(changes, syncEngine: syncEngine)

        case let .sentDatabaseChanges(sent):
            await handleSentDatabaseChanges(sent, syncEngine: syncEngine)

        case let .fetchedRecordZoneChanges(changes):
            await handleFetchedZoneChanges(changes)

        case let .sentRecordZoneChanges(sent):
            await handleSentZoneChanges(sent, syncEngine: syncEngine)

        case .willFetchChanges, .willSendChanges:
            await MainActor.run { onStatusChange(.syncing) }

        case .didFetchChanges, .didSendChanges:
            await MainActor.run { onStatusChange(.synced(Date())) }

        case .willFetchRecordZoneChanges,
             .didFetchRecordZoneChanges:
            break

        @unknown default:
            break
        }
    }

    private func handleFetchedDatabaseChanges(
        _ changes: CKSyncEngine.Event.FetchedDatabaseChanges,
        syncEngine: CKSyncEngine
    ) async {
        let zoneDeleted = changes.deletions.contains { $0.zoneID == zoneID }
        guard zoneDeleted else { return }
        await resetAndRecreateZone(syncEngine: syncEngine, reenqueueAll: true)
    }

    private func handleSentDatabaseChanges(
        _ sent: CKSyncEngine.Event.SentDatabaseChanges,
        syncEngine: CKSyncEngine
    ) async {
        for failed in sent.failedZoneSaves where failed.zone.zoneID == zoneID {
            switch failed.error.code {
            case .zoneBusy, .requestRateLimited, .serviceUnavailable:
                let msg = failed.error.localizedDescription
                await MainActor.run { onStatusChange(.error("Retrying shortly: \(msg)")) }
            case .notAuthenticated:
                await MainActor.run { onStatusChange(.accountUnavailable) }
            default:
                let msg = failed.error.localizedDescription
                await MainActor.run { onStatusChange(.error(msg)) }
            }
        }
    }

    private func resetAndRecreateZone(syncEngine: CKSyncEngine, reenqueueAll: Bool) async {
        try? await store.clearAllRecordSystemFields()
        syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        if reenqueueAll {
            try? await store.enqueueAllLocalRecordsForSync()
        }
        if let pending = try? await store.pendingSyncChanges(), !pending.isEmpty {
            let recordChanges: [CKSyncEngine.PendingRecordZoneChange] = pending.map { change in
                let recordID = CKRecord.ID(
                    recordName: "\(change.recordKind.rawValue):\(change.recordKey)",
                    zoneID: zoneID
                )
                return change.isDeletion ? .deleteRecord(recordID) : .saveRecord(recordID)
            }
            syncEngine.state.add(pendingRecordZoneChanges: recordChanges)
        }
    }

    private func handleFetchedZoneChanges(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) async {
        var mergedAny = false
        for modification in changes.modifications {
            if let (kind, key) = CloudKitRecordCodec.parseRecordName(modification.record.recordID.recordName) {
                let fieldsData = CloudKitRecordCodec.archiveSystemFields(of: modification.record)
                try? await store.saveRecordSystemFields(fieldsData, kind: kind, key: key)
            }
            if await CloudKitRecordMapper.applyRemoteRecord(modification.record, to: store) {
                mergedAny = true
            }
        }
        for deletion in changes.deletions {
            if let (kind, key) = CloudKitRecordCodec.parseRecordName(deletion.recordID.recordName) {
                try? await store.deleteRecordSystemFields(kind: kind, key: key)
            }
            if await CloudKitRecordMapper.applyRemoteDeletion(deletion.recordID, to: store) {
                mergedAny = true
            }
        }
        if mergedAny {
            await onRemoteMerge()
        }
        await MainActor.run { onStatusChange(.synced(Date())) }
    }

    private struct SentZoneOutcome {
        var mergedConflict = false
        var needsZoneRecreate = false
        var userDeletedZone = false
    }

    private func handleSentZoneChanges(
        _ sent: CKSyncEngine.Event.SentRecordZoneChanges,
        syncEngine: CKSyncEngine
    ) async {
        await clearSuccessfullySentRecords(sent)
        var outcome = SentZoneOutcome()
        await handleFailedRecordSaves(sent.failedRecordSaves, syncEngine: syncEngine, outcome: &outcome)
        await handleFailedRecordDeletes(sent.failedRecordDeletes, outcome: &outcome)

        if outcome.userDeletedZone {
            await resetAndRecreateZone(syncEngine: syncEngine, reenqueueAll: true)
        } else if outcome.needsZoneRecreate {
            await resetAndRecreateZone(syncEngine: syncEngine, reenqueueAll: false)
        }
        if outcome.mergedConflict {
            await onRemoteMerge()
        }
    }

    private func clearSuccessfullySentRecords(_ sent: CKSyncEngine.Event.SentRecordZoneChanges) async {
        var cleared: [(SyncableRecordKind, String)] = []
        for saved in sent.savedRecords {
            if let parsed = CloudKitRecordCodec.parseRecordName(saved.recordID.recordName) {
                let fieldsData = CloudKitRecordCodec.archiveSystemFields(of: saved)
                try? await store.saveRecordSystemFields(fieldsData, kind: parsed.0, key: parsed.1)
                cleared.append(parsed)
            }
        }
        for deletedID in sent.deletedRecordIDs {
            if let parsed = CloudKitRecordCodec.parseRecordName(deletedID.recordName) {
                try? await store.deleteRecordSystemFields(kind: parsed.0, key: parsed.1)
                cleared.append(parsed)
            }
        }
        try? await store.clearPendingSyncChanges(cleared)
    }

    private func handleFailedRecordSaves(
        _ failures: [CKSyncEngine.Event.SentRecordZoneChanges.FailedRecordSave],
        syncEngine: CKSyncEngine,
        outcome: inout SentZoneOutcome
    ) async {
        var retrySaves: [CKSyncEngine.PendingRecordZoneChange] = []
        var serverWonCleared: [(SyncableRecordKind, String)] = []

        for failed in failures {
            switch failed.error.code {
            case .serverRecordChanged:
                guard let serverRecord = failed.error.serverRecord,
                      let (kind, key) = CloudKitRecordCodec.parseRecordName(serverRecord.recordID.recordName) else {
                    continue
                }
                let fieldsData = CloudKitRecordCodec.archiveSystemFields(of: serverRecord)
                try? await store.saveRecordSystemFields(fieldsData, kind: kind, key: key)
                let localWins = await CloudKitRecordCodec.localWinsConflict(
                    kind: kind, key: key, serverRecord: serverRecord, store: store
                )
                if localWins {
                    retrySaves.append(.saveRecord(serverRecord.recordID))
                } else {
                    if await CloudKitRecordMapper.applyRemoteRecord(serverRecord, to: store) {
                        outcome.mergedConflict = true
                    }
                    serverWonCleared.append((kind, key))
                }
            case .zoneNotFound:
                outcome.needsZoneRecreate = true
            case .userDeletedZone:
                outcome.userDeletedZone = true
            case .zoneBusy, .requestRateLimited, .serviceUnavailable:
                let message = failed.error.localizedDescription
                await MainActor.run { onStatusChange(.error("Backing off: \(message)")) }
            default:
                break
            }
        }

        if !serverWonCleared.isEmpty {
            try? await store.clearPendingSyncChanges(serverWonCleared)
        }
        if !retrySaves.isEmpty {
            syncEngine.state.add(pendingRecordZoneChanges: retrySaves)
        }
    }

    private func handleFailedRecordDeletes(
        _ failures: [CKRecord.ID: CKError],
        outcome: inout SentZoneOutcome
    ) async {
        var clearedDeletes: [(SyncableRecordKind, String)] = []
        for (recordID, error) in failures {
            switch error.code {
            case .unknownItem:
                if let parsed = CloudKitRecordCodec.parseRecordName(recordID.recordName) {
                    try? await store.deleteRecordSystemFields(kind: parsed.0, key: parsed.1)
                    clearedDeletes.append(parsed)
                }
            case .zoneNotFound:
                outcome.needsZoneRecreate = true
            case .userDeletedZone:
                outcome.userDeletedZone = true
            case .zoneBusy, .requestRateLimited, .serviceUnavailable:
                let message = error.localizedDescription
                await MainActor.run { onStatusChange(.error("Backing off: \(message)")) }
            default:
                break
            }
        }
        if !clearedDeletes.isEmpty {
            try? await store.clearPendingSyncChanges(clearedDeletes)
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

        var recordsByID: [CKRecord.ID: CKRecord] = [:]
        var orphanedKeys: [(SyncableRecordKind, String)] = []

        for change in changes {
            guard case let .saveRecord(recordID) = change else { continue }
            guard let (kind, key) = CloudKitRecordCodec.parseRecordName(recordID.recordName) else { continue }
            if let record = await CloudKitRecordMapper.makeRecord(
                recordID: recordID,
                kind: kind,
                key: key,
                store: store,
                snapshot: snapshot
            ) {
                recordsByID[recordID] = record
            } else {
                orphanedKeys.append((kind, key))
            }
        }

        if !orphanedKeys.isEmpty {
            try? await store.clearPendingSyncChanges(orphanedKeys)
        }

        let validChanges = changes.filter { change in
            if case let .saveRecord(recordID) = change {
                return recordsByID[recordID] != nil
            }
            return true
        }
        guard !validChanges.isEmpty else { return nil }

        let capturedRecords = recordsByID
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: validChanges) { recordID in
            capturedRecords[recordID]
        }
    }
}
