import DhammaCore
import Foundation

public struct OpenedStateStore: Sendable {
    public let store: UserStateStore
    public let isFallback: Bool
    public let downloadsDir: URL?
    public let errorMessage: String?
}

/// Navigation helpers, deep-link routing, queue/completion operations, bookmarks, PDF resume, and startup helpers.
public extension AppModel {
    static func openStateStoreWithFallback(isScenario: Bool) -> OpenedStateStore {
        if isScenario {
            guard let memoryStore = UserStateStore.openFallbackInMemory() else {
                fatalError("Unable to initialize SQLite in-memory store for scenario runner.")
            }
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("DhammaEchoScenarioDownloads", isDirectory: true)
            return OpenedStateStore(store: memoryStore, isFallback: true, downloadsDir: dir, errorMessage: nil)
        }
        do {
            let store = try UserStateStore(databaseURL: AppStoragePaths.userStateDatabaseURL())
            return OpenedStateStore(store: store, isFallback: false, downloadsDir: nil, errorMessage: nil)
        } catch {
            guard let memoryStore = UserStateStore.openFallbackInMemory() else {
                fatalError("Unable to open local or in-memory SQLite store: \(error.localizedDescription)")
            }
            let message = "Could not open local state database (\(error.localizedDescription)). "
                + "Running in temporary memory mode; iCloud sync is paused to protect your library."
            return OpenedStateStore(store: memoryStore, isFallback: true, downloadsDir: nil, errorMessage: message)
        }
    }

    func openExplore(kind: MediaKind = .all) {
        pendingExploreKind = kind
        selectedRoute = .explore
    }

    func openLibrary(segment: LibrarySegment) {
        pendingLibrarySegment = segment
        selectedRoute = .library
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme == "dhammaecho" else { return }
        switch url.host {
        case "resume":
            resumeLastTalk()
        case "talk":
            if let raw = url.pathComponents.dropFirst().first, let id = Int64(raw) {
                Task {
                    if let talk = try? await catalogue?.talk(id: id) {
                        play(talk: talk)
                    }
                }
            }
        case "teacher":
            if let raw = url.pathComponents.dropFirst().first, let id = Int64(raw) {
                let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                let shouldPlay = components?.queryItems?.contains(where: { $0.name == "play" && $0.value == "1" }) ?? false
                Task {
                    let playableOnly = !userState.settings.includeArchivalFormats
                    if let detail = try? await catalogue?.teacherDetail(id: id, playableOnly: playableOnly) {
                        selectedRoute = .teachers
                        pendingTeacherDestination = Teacher(
                            id: detail.id,
                            name: detail.name,
                            nameMyanmar: detail.nameMyanmar,
                            talkCount: detail.talkCount,
                            isFeatured: detail.isFeatured
                        )
                        if shouldPlay, let firstPlayable = detail.topTalks.first(where: \.isPlayableNatively) {
                            play(talk: firstPlayable)
                        }
                    }
                }
            }
        default:
            break
        }
    }

    // MARK: - Queue & Completion Operations

    func playFromQueue(at index: Int) {
        guard index >= 0 && index < queueTalks.count else { return }
        let target = queueTalks[index]
        var updatedIds = userState.queue
        if index < updatedIds.count {
            updatedIds.remove(at: index)
        } else {
            updatedIds.removeAll { $0 == target.id }
        }
        play(talk: target)
        Task {
            try? await stateStore.setQueue(updatedIds)
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
        }
    }

    func toggleCompleted(talkId: Int64) {
        Task {
            let completed = (try? await stateStore.toggleTalkCompleted(talkId: talkId)) ?? false
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
            showToast(completed ? "Marked as completed." : "Marked as unplayed.")
        }
    }

    func isCompleted(_ talkId: Int64) -> Bool {
        userState.completedTalkIDs.contains(talkId)
    }

    // MARK: - Study Bookmarks & PDF Reading Position

    func addBookmark(talkId: Int64, position: Double = 0, pageIndex: Int? = nil, note: String = "") {
        let bookmark = StudyBookmark(talkId: talkId, position: position, pageIndex: pageIndex, note: note)
        Task {
            try? await stateStore.saveBookmark(bookmark)
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
            showToast("Bookmark saved.")
        }
    }

    func deleteBookmark(id: String) {
        Task {
            try? await stateStore.deleteBookmark(id: id)
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
        }
    }

    func savePDFPage(talkId: Int64, pageIndex: Int) {
        let existing = userState.resumes[talkId]
        let entry = ResumeEntry(
            talkId: talkId,
            position: existing?.position ?? 0,
            duration: existing?.duration ?? 0,
            pageIndex: pageIndex,
            updatedAt: Int64(Date().timeIntervalSince1970)
        )
        var nextResumes = userState.resumes
        nextResumes[talkId] = entry
        userState = UserStateSnapshot(
            favorites: userState.favorites,
            history: userState.history,
            resumes: nextResumes,
            bookmarks: userState.bookmarks,
            queue: userState.queue,
            downloads: userState.downloads,
            settings: userState.settings,
            currentTalkId: userState.currentTalkId,
            completedTalkIDs: userState.completedTalkIDs,
            meditationSessions: userState.meditationSessions
        )

        pdfSaveTask?.cancel()
        pdfSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            try? await stateStore.saveResume(entry)
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
        }
    }

    // MARK: - Widget Integration

    func writeFeaturedWidgetSnapshot() {
        let ids: [Int64] = [7283, 20099, 2576, 15183]
        Task {
            guard let talks = try? await catalogue?.talks(ids: ids), !talks.isEmpty else { return }
            let featured = talks.map { WidgetFeaturedDiscourse(id: $0.id, title: $0.displayTitle, teacher: $0.teacherName) }
            if let data = try? JSONEncoder().encode(featured) {
                try? data.write(to: AppStoragePaths.widgetFeaturedURL(), options: .atomic)
            }
        }
    }

    func registerWidgetActionObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let name = CFNotificationName("com.aungmyokyaw.dhammaecho.widgetAction" as CFString)
        CFNotificationCenterAddObserver(
            center,
            nil,
            { _, _, _, _, _ in
                Task { @MainActor in
                    AppModel.shared.consumePendingWidgetAction()
                }
            },
            name.rawValue,
            nil,
            .deliverImmediately
        )
    }

    func consumePendingWidgetAction() {
        let url = AppStoragePaths.widgetActionURL()
        guard let data = try? Data(contentsOf: url),
              let action = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !action.isEmpty else {
            return
        }
        try? FileManager.default.removeItem(at: url)
        switch action {
        case "toggle":
            resumeLastTalk()
        case "skipForward":
            playback.skip(by: 15)
        default:
            break
        }
    }
}
