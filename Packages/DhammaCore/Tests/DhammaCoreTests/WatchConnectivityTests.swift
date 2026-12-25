import Foundation
import Testing
@testable import DhammaCore

@Suite("WatchConnectivity")
struct WatchConnectivityTests {
    @Test("Incoming librarySnapshot writes widget-resume-snapshot.json and merges newer offline resume")
    @MainActor
    func snapshotAndOfflineResumeMerge() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dhamma-watch-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = WatchConnectivityManager(storageDirectory: tempDir)
        let olderResume = ResumeEntry(talkId: 5001, position: 320, duration: 1800, updatedAt: 5_000)
        manager.recordLocalResume(olderResume)

        let track = WatchTrackMetadata(
            id: 5001,
            title: "Metta Discourse",
            teacherName: "Sayadaw U Jotika",
            format: "mp3",
            resumePosition: 60,
            resumeDuration: 1800,
            updatedAt: 2_000
        )
        let incoming = WatchLibrarySnapshot(
            generatedAt: 3_000,
            currentTalk: track,
            recent: [track],
            favorites: [],
            queue: [],
            isPhonePlaying: true
        )
        let data = try JSONEncoder().encode(incoming)
        await manager.handleIncomingPayload(["librarySnapshot": data])

        // Local Watch resume (updatedAt 5000, pos 320) wins over older incoming snapshot (updatedAt 2000, pos 60).
        #expect(manager.syncedSnapshot.currentTalk?.resumePosition == 320)

        let widgetData = try Data(contentsOf: tempDir.appendingPathComponent(AppIdentifiers.widgetSnapshotFileName))
        let widgetSnap = try JSONDecoder().decode(WidgetResumeSnapshot.self, from: widgetData)
        #expect(widgetSnap.talkId == 5001)
        #expect(widgetSnap.position == 320)
    }

    @Test("File transfer completion only records transferredTalkIDs when error is nil")
    @MainActor
    func transferCompletionTracksErrors() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dhamma-watch-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = WatchConnectivityManager(storageDirectory: tempDir)
        let failErr = NSError(domain: "WCSessionTest", code: 7004, userInfo: [NSLocalizedDescriptionKey: "Watch unreachable"])
        manager.handleFileTransferCompletion(talkId: 8801, error: failErr)
        #expect(!manager.transferredTalkIDs.contains(8801))
        #expect(manager.lastStatusMessage?.contains("failed") == true)

        manager.handleFileTransferCompletion(talkId: 8802, error: nil)
        #expect(manager.transferredTalkIDs.contains(8802))
        #expect(manager.lastStatusMessage == "Sent to Apple Watch.")
    }
}
