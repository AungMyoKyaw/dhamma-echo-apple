import Foundation
import Observation

#if canImport(WatchConnectivity)
import WatchConnectivity
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Coordinates iPhone ↔ Apple Watch state snapshots, offline MP3 file transfers,
/// resume position updates, and remote playback controls.
/// Compiles cleanly on macOS as a lightweight inactive stub.
@MainActor
@Observable
public final class WatchConnectivityManager: NSObject {
    public private(set) var isSupported = false
    public private(set) var isReachable = false
    public private(set) var isWatchAppInstalled = false
    public private(set) var syncedSnapshot: WatchLibrarySnapshot = .empty
    public private(set) var transferredTalkIDs: Set<Int64> = []
    public private(set) var activeTransferProgress: [Int64: Double] = [:]
    public private(set) var localWatchTracks: [WatchTrackMetadata] = []
    public private(set) var lastStatusMessage: String?

    private let storageRootURL: URL?
    private var localResumes: [Int64: ResumeEntry] = [:]
    private var lastWidgetReloadDate: Date = .distantPast
    private var lastPhoneResumeTransferDate: Date = .distantPast
    private var onRemoteResumeReceived: (@MainActor (ResumeEntry) async -> Void)?
    private var onRemoteCommandReceived: (@MainActor (WatchRemoteCommand, Int64?) async -> Void)?
    private var onTransferStatusChanged: (@MainActor (String) -> Void)?

    public init(storageDirectory: URL? = nil) {
        self.storageRootURL = storageDirectory
        super.init()
        loadPersistedWatchState()
        activateSessionIfSupported()
    }

    public func configureHandlers(
        onRemoteResumeReceived: @escaping @MainActor (ResumeEntry) async -> Void,
        onRemoteCommandReceived: @escaping @MainActor (WatchRemoteCommand, Int64?) async -> Void,
        onTransferStatusChanged: (@MainActor (String) -> Void)? = nil
    ) {
        self.onRemoteResumeReceived = onRemoteResumeReceived
        self.onRemoteCommandReceived = onRemoteCommandReceived
        self.onTransferStatusChanged = onTransferStatusChanged
    }

    public func localOfflineURL(forTalkId talkId: Int64) -> URL? {
        let candidate = watchAudioDirectory().appendingPathComponent("talk-\(talkId).mp3")
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    public func removeLocalWatchTrack(talkId: Int64) {
        let fileURL = watchAudioDirectory().appendingPathComponent("talk-\(talkId).mp3")
        try? FileManager.default.removeItem(at: fileURL)
        localWatchTracks.removeAll { $0.id == talkId }
        transferredTalkIDs.remove(talkId)
        persistLocalWatchManifest()
    }

    #if DEBUG
    public func configureScenarioPreview(
        syncedSnapshot: WatchLibrarySnapshot,
        localWatchTracks: [WatchTrackMetadata] = [],
        transferredTalkIDs: Set<Int64> = [],
        activeTransferProgress: [Int64: Double] = [:]
    ) {
        self.syncedSnapshot = syncedSnapshot
        self.localWatchTracks = localWatchTracks
        self.transferredTalkIDs = transferredTalkIDs
        self.activeTransferProgress = activeTransferProgress
    }
    #endif

    // MARK: - iPhone -> Watch Operations

    public func pushLibrarySnapshot(_ snapshot: WatchLibrarySnapshot) {
        #if os(iOS) && canImport(WatchConnectivity)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        do {
            try session.updateApplicationContext(["librarySnapshot": data])
        } catch {
            lastStatusMessage = error.localizedDescription
        }
        #endif
    }

    public func sendAudioFileToWatch(talk: Talk, localFileURL: URL) {
        #if os(iOS) && canImport(WatchConnectivity)
        guard WCSession.isSupported() else {
            lastStatusMessage = "Apple Watch is not paired."
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated else {
            lastStatusMessage = "Watch session not active."
            return
        }
        guard FileManager.default.fileExists(atPath: localFileURL.path) else {
            lastStatusMessage = "Download the MP3 on iPhone before sending to Watch."
            return
        }
        let metadata = WatchTrackMetadata(talk: talk)
        guard let metaData = try? JSONEncoder().encode(metadata) else { return }
        let transfer = session.transferFile(localFileURL, metadata: [
            "talkId": talk.id,
            "trackMetadata": metaData,
        ])
        activeTransferProgress[talk.id] = 0.05
        observeTransferProgress(transfer, talkId: talk.id)
        #endif
    }

    // MARK: - Watch -> iPhone Operations & Offline Resume

    public func recordLocalResume(_ entry: ResumeEntry, forceWidgetReload: Bool = false) {
        if let existing = localResumes[entry.talkId],
           existing.updatedAt > entry.updatedAt || (existing.updatedAt == entry.updatedAt && existing.position >= entry.position) {
            return
        }
        localResumes[entry.talkId] = entry
        persistLocalResumes()
        localWatchTracks = localWatchTracks.map { applyResume(entry, to: $0) }
        syncedSnapshot = applyResumes(to: syncedSnapshot)
        let now = Date()
        if forceWidgetReload || now.timeIntervalSince(lastWidgetReloadDate) >= 60 {
            lastWidgetReloadDate = now
            persistLocalWatchManifest()
            persistSnapshot(syncedSnapshot)
            writeWidgetSnapshot(from: syncedSnapshot)
        }
    }

    public func sendResumeToPhone(_ entry: ResumeEntry, forceSync: Bool = true) {
        recordLocalResume(entry, forceWidgetReload: forceSync)
        #if os(watchOS) && canImport(WatchConnectivity)
        let now = Date()
        guard forceSync || now.timeIntervalSince(lastPhoneResumeTransferDate) >= 60 else { return }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        guard let data = try? JSONEncoder().encode(entry) else { return }
        for transfer in session.outstandingUserInfoTransfers where transfer.userInfo["resumeUpdate"] != nil {
            transfer.cancel()
        }
        lastPhoneResumeTransferDate = now
        session.transferUserInfo(["resumeUpdate": data])
        #endif
    }

    public func sendRemoteCommandToPhone(_ command: WatchRemoteCommand, talkId: Int64? = nil) {
        #if os(watchOS) && canImport(WatchConnectivity)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        var payload: [String: Any] = ["remoteCommand": command.rawValue]
        if let talkId {
            payload["talkId"] = talkId
        }
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        } else {
            session.transferUserInfo(payload)
        }
        #endif
    }

    // MARK: - Session Activation & Persistence

    private func activateSessionIfSupported() {
        #if (os(iOS) || os(watchOS)) && canImport(WatchConnectivity)
        guard WCSession.isSupported() else {
            isSupported = false
            return
        }
        isSupported = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
        #else
        isSupported = false
        #endif
    }

    #if os(iOS) && canImport(WatchConnectivity)
    private func observeTransferProgress(_ transfer: WCSessionFileTransfer, talkId: Int64) {
        Task { [weak self] in
            while transfer.isTransferring {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.activeTransferProgress[talkId] != nil else { return }
                self.activeTransferProgress[talkId] = max(0.05, transfer.progress.fractionCompleted)
            }
        }
    }
    #endif

    public func handleFileTransferCompletion(talkId: Int64, error: (any Error)?) {
        activeTransferProgress[talkId] = nil
        if let error {
            let message = "Watch transfer failed: \(error.localizedDescription)"
            lastStatusMessage = message
            onTransferStatusChanged?(message)
        } else {
            transferredTalkIDs.insert(talkId)
            let message = "Sent to Apple Watch."
            lastStatusMessage = message
            onTransferStatusChanged?(message)
        }
    }

    private func effectiveStorageRoot() -> URL {
        let root = storageRootURL ?? AppStoragePaths.sharedContainerDirectory()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func watchAudioDirectory() -> URL {
        let dir = effectiveStorageRoot().appendingPathComponent("WatchAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func watchSnapshotFileURL() -> URL {
        effectiveStorageRoot().appendingPathComponent(AppIdentifiers.watchLibrarySnapshotFileName)
    }

    private func widgetSnapshotFileURL() -> URL {
        effectiveStorageRoot().appendingPathComponent(AppIdentifiers.widgetSnapshotFileName)
    }

    private func watchManifestURL() -> URL {
        watchAudioDirectory().appendingPathComponent("manifest.json")
    }

    private func watchResumesURL() -> URL {
        watchAudioDirectory().appendingPathComponent("watch-resumes.json")
    }

    private func loadPersistedWatchState() {
        if let data = try? Data(contentsOf: watchResumesURL()),
           let decoded = try? JSONDecoder().decode([Int64: ResumeEntry].self, from: data) {
            localResumes = decoded
        }
        if let data = try? Data(contentsOf: watchSnapshotFileURL()),
           let decoded = try? JSONDecoder().decode(WatchLibrarySnapshot.self, from: data) {
            syncedSnapshot = applyResumes(to: decoded)
        }
        if let data = try? Data(contentsOf: watchManifestURL()),
           let decoded = try? JSONDecoder().decode([WatchTrackMetadata].self, from: data) {
            localWatchTracks = decoded
                .filter { localOfflineURL(forTalkId: $0.id) != nil }
                .map { track in
                    guard let resume = localResumes[track.id] else { return track }
                    return applyResume(resume, to: track)
                }
            transferredTalkIDs = Set(localWatchTracks.map(\.id))
        }
    }

    private func persistSnapshot(_ snapshot: WatchLibrarySnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: watchSnapshotFileURL(), options: .atomic)
        }
    }

    private func persistLocalWatchManifest() {
        if let data = try? JSONEncoder().encode(localWatchTracks) {
            try? data.write(to: watchManifestURL(), options: .atomic)
        }
    }

    private func persistLocalResumes() {
        if let data = try? JSONEncoder().encode(localResumes) {
            try? data.write(to: watchResumesURL(), options: .atomic)
        }
    }

    private func applyResume(_ resume: ResumeEntry, to track: WatchTrackMetadata) -> WatchTrackMetadata {
        guard resume.talkId == track.id, resume.updatedAt >= track.updatedAt else { return track }
        return WatchTrackMetadata(
            id: track.id,
            title: track.title,
            teacherName: track.teacherName,
            format: track.format,
            durationText: track.durationText,
            streamURLString: track.streamURLString,
            resumePosition: resume.position,
            resumeDuration: resume.duration,
            updatedAt: resume.updatedAt
        )
    }

    private func applyResumes(to snapshot: WatchLibrarySnapshot) -> WatchLibrarySnapshot {
        guard !localResumes.isEmpty else { return snapshot }
        let merge: (WatchTrackMetadata) -> WatchTrackMetadata = { track in
            guard let resume = self.localResumes[track.id] else { return track }
            return self.applyResume(resume, to: track)
        }
        return WatchLibrarySnapshot(
            generatedAt: snapshot.generatedAt,
            currentTalk: snapshot.currentTalk.map(merge),
            recent: snapshot.recent.map(merge),
            favorites: snapshot.favorites.map(merge),
            queue: snapshot.queue.map(merge),
            isPhonePlaying: snapshot.isPhonePlaying,
            playbackRate: snapshot.playbackRate,
            repeatMode: snapshot.repeatMode
        )
    }

    private func writeWidgetSnapshot(from snapshot: WatchLibrarySnapshot) {
        guard let target = snapshot.currentTalk ?? snapshot.recent.first else { return }
        let widgetSnap = WidgetResumeSnapshot(
            talkId: target.id,
            title: target.title,
            teacherName: target.teacherName,
            position: target.resumePosition,
            duration: target.resumeDuration,
            isPlaying: snapshot.isPhonePlaying,
            updatedAt: Date()
        )
        if let data = try? JSONEncoder().encode(widgetSnap) {
            try? data.write(to: widgetSnapshotFileURL(), options: .atomic)
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    public func handleIncomingPayload(_ payload: [String: Any]) async {
        if let snapshotData = payload["librarySnapshot"] as? Data,
           let snapshot = try? JSONDecoder().decode(WatchLibrarySnapshot.self, from: snapshotData) {
            let merged = applyResumes(to: snapshot)
            syncedSnapshot = merged
            persistSnapshot(merged)
            writeWidgetSnapshot(from: merged)
        }
        if let resumeData = payload["resumeUpdate"] as? Data,
           let entry = try? JSONDecoder().decode(ResumeEntry.self, from: resumeData) {
            recordLocalResume(entry)
            await onRemoteResumeReceived?(entry)
        }
        if let commandRaw = payload["remoteCommand"] as? String,
           let command = WatchRemoteCommand(rawValue: commandRaw) {
            let talkId = payload["talkId"] as? Int64
            await onRemoteCommandReceived?(command, talkId)
        }
    }

    fileprivate func handleReceivedFile(at tempURL: URL, metadata: [String: Any]?) {
        guard let metaData = metadata?["trackMetadata"] as? Data,
              let track = try? JSONDecoder().decode(WatchTrackMetadata.self, from: metaData) else {
            return
        }
        let destination = watchAudioDirectory().appendingPathComponent("talk-\(track.id).mp3")
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try? fm.removeItem(at: destination)
        }
        do {
            try fm.copyItem(at: tempURL, to: destination)
            localWatchTracks.removeAll { $0.id == track.id }
            localWatchTracks.insert(track, at: 0)
            transferredTalkIDs.insert(track.id)
            persistLocalWatchManifest()
        } catch {
            lastStatusMessage = error.localizedDescription
        }
    }
}

#if (os(iOS) || os(watchOS)) && canImport(WatchConnectivity)
extension WatchConnectivityManager: WCSessionDelegate {
    nonisolated public func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        let reachable = session.isReachable
        #if os(iOS)
        let installed = session.isWatchAppInstalled
        #else
        let installed = true
        #endif
        Task { @MainActor in
            self.isReachable = reachable
            self.isWatchAppInstalled = installed
            if let error {
                self.lastStatusMessage = error.localizedDescription
            }
        }
    }

    #if os(iOS)
    nonisolated public func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated public func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif

    nonisolated public func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isReachable = reachable
        }
    }

    nonisolated public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let snapshotData = applicationContext["librarySnapshot"] as? Data
        Task { @MainActor in
            if let snapshotData {
                await self.handleIncomingPayload(["librarySnapshot": snapshotData])
            }
        }
    }

    nonisolated public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let resumeData = userInfo["resumeUpdate"] as? Data
        let commandRaw = userInfo["remoteCommand"] as? String
        let talkId = userInfo["talkId"] as? Int64
        Task { @MainActor in
            var dict: [String: Any] = [:]
            if let resumeData { dict["resumeUpdate"] = resumeData }
            if let commandRaw { dict["remoteCommand"] = commandRaw }
            if let talkId { dict["talkId"] = talkId }
            await self.handleIncomingPayload(dict)
        }
    }

    nonisolated public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let commandRaw = message["remoteCommand"] as? String
        let talkId = message["talkId"] as? Int64
        Task { @MainActor in
            var dict: [String: Any] = [:]
            if let commandRaw { dict["remoteCommand"] = commandRaw }
            if let talkId { dict["talkId"] = talkId }
            await self.handleIncomingPayload(dict)
        }
    }

    nonisolated public func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let tempCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("watch-rx-\(UUID().uuidString).mp3")
        try? FileManager.default.copyItem(at: file.fileURL, to: tempCopy)
        let metaData = file.metadata?["trackMetadata"] as? Data
        Task { @MainActor in
            defer { try? FileManager.default.removeItem(at: tempCopy) }
            if let metaData {
                self.handleReceivedFile(at: tempCopy, metadata: ["trackMetadata": metaData])
            }
        }
    }

    nonisolated public func session(
        _ session: WCSession,
        didFinish fileTransfer: WCSessionFileTransfer,
        error: (any Error)?
    ) {
        guard let talkId = fileTransfer.file.metadata?["talkId"] as? Int64 else { return }
        Task { @MainActor in
            self.handleFileTransferCompletion(talkId: talkId, error: error)
        }
    }
}
#endif
