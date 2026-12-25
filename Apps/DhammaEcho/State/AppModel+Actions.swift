import DhammaCore
import Foundation

/// Navigation helpers, deep-link routing, queue operations, bookmarks, and Watch snapshot sync.
public extension AppModel {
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
                Task {
                    if let detail = try? await catalogue?.teacherDetail(id: id) {
                        selectedRoute = .teachers
                        #if DEBUG
                        scenarioTeacherDestination = Teacher(
                            id: detail.id,
                            name: detail.name,
                            nameMyanmar: detail.nameMyanmar,
                            talkCount: detail.talkCount,
                            isFeatured: detail.isFeatured
                        )
                        #endif
                        _ = detail
                    }
                }
            }
        default:
            break
        }
    }

    // MARK: - Queue Operations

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
        Task {
            try? await stateStore.saveResume(entry)
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
        }
    }
}
