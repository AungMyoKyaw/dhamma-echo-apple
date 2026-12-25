import DhammaCore
import Foundation
import Observation
import SwiftUI

public enum LibrarySegment: String, CaseIterable, Hashable, Identifiable {
    case favorites = "Favorites"
    case bookmarks = "Bookmarks"
    case history = "History"
    case downloads = "Downloads"
    case queue = "Queue"

    public var id: String { rawValue }
}

public enum AppRoute: String, CaseIterable, Hashable, Identifiable {
    case home
    case explore
    case teachers
    case collections
    case library
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: "Home"
        case .explore: "Explore"
        case .teachers: "Teachers"
        case .collections: "Collections"
        case .library: "Library"
        case .settings: "Settings"
        }
    }

    public var localizedTitle: LocalizedStringKey {
        LocalizedStringKey(title)
    }

    public var systemImage: String {
        switch self {
        case .home: "house"
        case .explore: "magnifyingglass"
        case .teachers: "person.2"
        case .collections: "square.stack"
        case .library: "books.vertical"
        case .settings: "gearshape"
        }
    }
}

@MainActor
@Observable
public final class AppModel {
    public static let shared = AppModel()

    public let catalogue: CatalogueStore?
    public let stateStore: UserStateStore
    public let isUsingFallbackMemoryStore: Bool
    public let syncManager: CloudKitSyncManager
    public let downloadManager: DownloadManager
    public let playback: PlaybackController
    public let watchBridge: WatchConnectivityManager
    public let meditation = MeditationController()
    public let transcriptManager = TranscriptManager()

    public var selectedRoute: AppRoute = .home
    public var pendingExploreKind: MediaKind?
    public var pendingLibrarySegment: LibrarySegment?
    public var pendingTeacherDestination: Teacher?
    public var pendingCollectionDestination: CollectionSummary?
    public var summary: CatalogueSummary = .empty
    public var featuredTeachers: [Teacher] = []
    public var categories: [CategoryItem] = []
    public var userState: UserStateSnapshot = .empty

    public var recentTalks: [Talk] = []
    public var favoriteTalks: [Talk] = []
    public var queueTalks: [Talk] = []
    public var downloadedTalks: [Talk] = []
    public var bookmarkedTalks: [Int64: Talk] = [:]

    public var isQuickJumpPresented = false
    public var isNowPlayingPresented = false
    public var isQueuePresented = false
    public var isVideoPresented = false
    public var isMeditationPresented = false
    public var isInspectorPresented = false
    public var showMenuBarExtra = true
    public var activePDFTalk: Talk?
    public var activePDFURL: URL?
    public var toastMessage: String?
    public var bootstrapError: String?

    var lastCloudSyncScheduleDate: Date = .distantPast
    var pdfSaveTask: Task<Void, Never>?

    #if DEBUG
    public var scenarioExploreSearch = ""
    public var scenarioExploreLanguage: String?
    public var scenarioExplorePlayableOnly = false
    public var scenarioTeachersFeaturedOnly = false
    public var scenarioQuickJumpQuery = ""
    public var scenarioOpenMobileSettings = false
    #endif

    public var currentLocale: Locale {
        userState.settings.appLanguage.locale
    }

    public init() {
        BaganTheme.registerBundledFonts()

        let dbURL = Bundle.main.url(forResource: "dhamma", withExtension: "db")
        if let dbURL, let openedCatalogue = try? CatalogueStore(databaseURL: dbURL) {
            self.catalogue = openedCatalogue
        } else {
            self.catalogue = nil
            self.bootstrapError = "Could not open bundled dhamma.db catalogue."
        }

        let isScenario: Bool
        #if DEBUG
        isScenario = ScenarioRunner.currentScenarioID != nil
        if isScenario {
            self.showMenuBarExtra = false
        }
        #else
        isScenario = false
        #endif

        let opened = Self.openStateStoreWithFallback(isScenario: isScenario)
        self.stateStore = opened.store
        self.isUsingFallbackMemoryStore = opened.isFallback
        if let err = opened.errorMessage {
            self.bootstrapError = err
        }
        self.syncManager = CloudKitSyncManager(store: opened.store)
        if let customDownloadsDir = opened.downloadsDir {
            self.downloadManager = DownloadManager(
                store: opened.store,
                downloadsDirectory: customDownloadsDir,
                useBackgroundSession: false
            )
        } else {
            self.downloadManager = DownloadManager(store: opened.store)
        }
        self.playback = PlaybackController()
        self.watchBridge = WatchConnectivityManager()

        wireCallbacks()
    }

    public func bootstrap() async {
        await refreshCatalogueOverview()
        #if DEBUG
        if let scenarioID = ScenarioRunner.currentScenarioID {
            await ScenarioRunner.apply(scenarioID: scenarioID, to: self)
            return
        }
        #endif
        await downloadManager.reconcileStorage()
        await refreshUserState()
        playback.applySettings(userState.settings)
        if isUsingFallbackMemoryStore {
            await syncManager.configure(enabled: false)
        } else {
            await syncManager.configure(enabled: userState.settings.iCloudSyncEnabled)
        }
        writeFeaturedWidgetSnapshot()
        pushWatchSnapshot()
        registerWidgetActionObserver()
    }

    public func refreshCatalogueOverview() async {
        guard let catalogue else { return }
        let playableOnly = !userState.settings.includeArchivalFormats
        do {
            async let sum = catalogue.summary()
            async let featured = catalogue.featuredTeachers(playableOnly: playableOnly)
            async let cats = catalogue.categories(playableOnly: playableOnly)
            summary = try await sum
            featuredTeachers = try await featured
            categories = try await cats
        } catch {
            bootstrapError = error.localizedDescription
        }
    }

    public func refreshUserState() async {
        do {
            let snap = try await stateStore.snapshot()
            userState = snap
            guard let catalogue else { return }

            let recentIds = snap.history.map(\.talkId)
            let favIds = snap.favorites.map(\.talkId)
            let queueIds = snap.queue
            let downloadIds = snap.downloads.values
                .sorted(by: { $0.createdAt > $1.createdAt })
                .map(\.talkId)
            let bookmarkTalkIds = Array(Set(snap.bookmarks.map(\.talkId)))

            async let recents = catalogue.talks(ids: recentIds)
            async let favs = catalogue.talks(ids: favIds)
            async let queued = catalogue.talks(ids: queueIds)
            async let downloaded = catalogue.talks(ids: downloadIds)
            async let bookmarked = catalogue.talks(ids: bookmarkTalkIds)

            recentTalks = (try? await recents) ?? []
            favoriteTalks = (try? await favs) ?? []
            queueTalks = (try? await queued) ?? []
            downloadedTalks = (try? await downloaded) ?? []
            let resolvedBookmarks = (try? await bookmarked) ?? []
            bookmarkedTalks = Dictionary(uniqueKeysWithValues: resolvedBookmarks.map { ($0.id, $0) })
            pushWatchSnapshot()
        } catch {
            showToast("Failed to refresh library state: \(error.localizedDescription)")
        }
    }

    // MARK: - Playback & Queue

    public func toggleOrPlay(talk: Talk) {
        if playback.currentTalk?.id == talk.id {
            if talk.isVideo {
                isVideoPresented = true
                if !playback.isPlaying {
                    playback.resume()
                }
            } else {
                playback.togglePlayPause()
            }
            return
        }
        play(talk: talk)
    }

    public func play(talk: Talk) {
        if talk.isEbook {
            openEbook(talk)
            return
        }
        guard talk.isPlayableNatively else {
            showToast("Format \(talk.formatBadge) is not natively playable on Apple devices.")
            return
        }

        let localURL = downloadManager.localFileURL(forTalkId: talk.id, downloads: userState.downloads)
        let savedResume = userState.resumes[talk.id]
        let resumePos = (savedResume?.isEffectivelyFinished == true) ? 0 : (savedResume?.position ?? 0)
        playback.play(talk: talk, localFileURL: localURL, resumeAt: resumePos)

        if talk.isVideo {
            isVideoPresented = true
        }

        Task {
            try? await stateStore.recordHistory(talkId: talk.id)
            try? await stateStore.setCurrentTalkId(talk.id)
            await refreshUserState()
            await syncManager.schedulePendingChanges()
        }
    }

    public func resumeLastTalk() {
        if let current = playback.currentTalk {
            playback.togglePlayPause()
            if current.isVideo { isVideoPresented = true }
            return
        }
        if let firstRecent = recentTalks.first {
            play(talk: firstRecent)
        }
    }

    public func playCollection(_ tracks: [Talk], startingAt index: Int = 0) {
        let playable = tracks.filter(\.isPlayableNatively)
        guard !playable.isEmpty else {
            showToast("No natively playable MP3/MP4 tracks in this collection.")
            return
        }
        let clamped = min(max(index, 0), playable.count - 1)
        let target = playable[clamped]
        let remaining = Array(playable.dropFirst(clamped + 1).map(\.id))

        play(talk: target)
        Task {
            try? await stateStore.setQueue(remaining)
            await refreshUserState()
            await syncManager.schedulePendingChanges()
        }
    }

    public func enqueue(_ talk: Talk, playNext: Bool = false) {
        guard talk.isPlayableNatively else {
            showToast("Only MP3 and MP4 talks can be queued.")
            return
        }
        var updated = userState.queue.filter { $0 != talk.id }
        if playNext {
            updated.insert(talk.id, at: 0)
        } else {
            updated.append(talk.id)
        }
        Task {
            try? await stateStore.setQueue(updated)
            await refreshUserState()
            await syncManager.schedulePendingChanges()
            showToast(playNext ? "Added to Play Next." : "Added to Up Next queue.")
        }
    }

    public func enqueueAll(_ talks: [Talk]) {
        let playableIds = talks.filter(\.isPlayableNatively).map(\.id)
        guard !playableIds.isEmpty else { return }
        var existing = userState.queue
        var seen = Set(existing)
        var addedCount = 0
        for id in playableIds where seen.insert(id).inserted {
            existing.append(id)
            addedCount += 1
        }
        guard addedCount > 0 else {
            showToast("All talks already in queue.")
            return
        }
        Task {
            try? await stateStore.setQueue(existing)
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
            showToast("Queued \(addedCount) talks.")
        }
    }

    public func removeFromQueue(at offsets: IndexSet) {
        var updated = userState.queue
        updated.remove(atOffsets: offsets)
        Task {
            try? await stateStore.setQueue(updated)
            await refreshUserState()
            await syncManager.schedulePendingChanges()
        }
    }

    public func moveQueue(from source: IndexSet, to destination: Int) {
        var updated = userState.queue
        updated.move(fromOffsets: source, toOffset: destination)
        Task {
            try? await stateStore.setQueue(updated)
            await refreshUserState()
            await syncManager.schedulePendingChanges()
        }
    }

    public func clearQueue() {
        Task {
            try? await stateStore.setQueue([])
            await refreshUserState()
            await syncManager.schedulePendingChanges()
            showToast("Cleared Up Next queue.")
        }
    }

    public func advanceToNextInQueue() async {
        guard !queueTalks.isEmpty else {
            if playback.repeatMode == .all, let current = playback.currentTalk {
                playback.seek(to: 0)
                playback.resume()
                _ = current
            }
            return
        }
        var updatedIds = userState.queue
        let nextTalk = queueTalks[0]
        if !updatedIds.isEmpty {
            updatedIds.removeFirst()
        }
        if playback.repeatMode == .all, let current = playback.currentTalk {
            updatedIds.append(current.id)
        }
        try? await stateStore.setQueue(updatedIds)
        await refreshUserState()
        play(talk: nextTalk)
    }

    public func advanceToPrevious() async {
        if playback.currentTime > 5 {
            playback.seek(to: 0)
            return
        }
        if recentTalks.count > 1 {
            play(talk: recentTalks[1])
        } else {
            playback.seek(to: 0)
        }
    }

    // MARK: - Toast & Callbacks

    public func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(for: .seconds(3))
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    private func wireCallbacks() {
        syncManager.setRemoteChangeHandler { [weak self] in
            await self?.refreshUserState()
        }

        downloadManager.setDownloadsChangedHandler { [weak self] in
            await self?.refreshUserState()
        }

        playback.configureCallbacks(
            onPersistResume: { [weak self] talkId, position, duration, forceSync in
                guard let self else { return }
                let entry = ResumeEntry(
                    talkId: talkId,
                    position: position,
                    duration: duration,
                    pageIndex: self.userState.resumes[talkId]?.pageIndex ?? 0,
                    updatedAt: Int64(Date().timeIntervalSince1970)
                )
                try? await self.stateStore.saveResume(entry)
                let now = Date()
                if !self.isUsingFallbackMemoryStore
                    && (forceSync || now.timeIntervalSince(self.lastCloudSyncScheduleDate) >= 60) {
                    self.lastCloudSyncScheduleDate = now
                    await self.syncManager.schedulePendingChanges()
                }
            },
            onAdvanceNext: { [weak self] in
                await self?.advanceToNextInQueue()
            },
            onAdvancePrevious: { [weak self] in
                await self?.advanceToPrevious()
            },
            onTrackCompleted: { [weak self] talkId in
                guard let self else { return }
                try? await self.stateStore.markTalkCompleted(talkId: talkId)
                await self.refreshUserState()
                if self.meditation.sitAfterTalkEnabled && !self.meditation.isRunning {
                    self.playback.pause()
                    self.meditation.start(talkId: talkId)
                    self.isMeditationPresented = true
                }
            }
        )

        meditation.setCompletionHandler { [weak self] session in
            guard let self else { return }
            try? await self.stateStore.saveMeditationSession(session)
            await self.refreshUserState()
            if !self.isUsingFallbackMemoryStore {
                await self.syncManager.schedulePendingChanges()
            }
            self.showToast("Sitting logged (\(session.durationSeconds / 60) min).")
        }

        watchBridge.configureHandlers(
            onRemoteResumeReceived: { [weak self] entry in
                guard let self else { return }
                try? await self.stateStore.saveResume(entry, recordPendingSync: true)
                await self.refreshUserState()
                if !self.isUsingFallbackMemoryStore {
                    await self.syncManager.schedulePendingChanges()
                }
            },
            onRemoteCommandReceived: { [weak self] command, talkId in
                guard let self else { return }
                switch command {
                case .playPause:
                    self.playback.togglePlayPause()
                case .skipForward:
                    self.playback.skip(by: 15)
                case .skipBackward:
                    self.playback.skip(by: -15)
                case .nextTrack:
                    await self.advanceToNextInQueue()
                case .playTalk:
                    if let talkId, let talk = try? await self.catalogue?.talk(id: talkId) {
                        self.play(talk: talk)
                    }
                }
                self.pushWatchSnapshot()
            },
            onTransferStatusChanged: { [weak self] message in
                self?.showToast(message)
            }
        )
    }
}
