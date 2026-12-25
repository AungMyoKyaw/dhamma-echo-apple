import DhammaCore
import Foundation
import Testing
@testable import Dhamma_Echo

@Suite("AppModelTests")
struct AppModelTests {
    @Test("savePDFPage updates in-memory resumes immediately for same-session reopen")
    @MainActor
    func pdfPageUpdatesInMemory() {
        let model = AppModel()
        model.savePDFPage(talkId: 7279, pageIndex: 14)
        #expect(model.userState.resumes[7279]?.pageIndex == 14)
    }

    @Test("Production teacher deep-link routes pendingTeacherDestination without DEBUG flags")
    @MainActor
    func teacherDeepLinkRouting() async throws {
        let model = AppModel()
        guard let url = URL(string: "dhammaecho://teacher/8") else {
            Issue.record("Invalid URL")
            return
        }
        model.handleDeepLink(url)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(model.selectedRoute == .teachers)
        #expect(model.pendingTeacherDestination?.id == 8)
    }

    @Test("refreshUserState retains more than 20 history items")
    @MainActor
    func fullHistoryRetention() async throws {
        let model = AppModel()
        for idx in 1...25 {
            try await model.stateStore.recordHistory(talkId: Int64(idx), playedAt: Int64(1000 + idx))
        }
        await model.refreshUserState()
        #expect(model.userState.history.count >= 25)
    }

    @Test("toggleCompleted updates userState.completedTalkIDs")
    @MainActor
    func completionToggle() async throws {
        let model = AppModel()
        let talkId: Int64 = 7283
        let before = model.isCompleted(talkId)
        model.toggleCompleted(talkId: talkId)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(model.isCompleted(talkId) == !before)
    }
}
