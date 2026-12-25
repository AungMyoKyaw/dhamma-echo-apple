import CloudKit
import Foundation
import Testing
@testable import DhammaCore

@Suite("BacklogRegressions")
struct BacklogRegressionTests {
    @Test("MyanmarText strips erroneous spaces before Myanmar combining marks")
    func combiningSpaceNormalization() {
        #expect(MyanmarText.normalize("မြောက်ဦးဆရာတော် ဘဒ္ဒန ္တဝါယာမိန္ဒ") == "မြောက်ဦးဆရာတော် ဘဒ္ဒန္တဝါယာမိန္ဒ")
        #expect(MyanmarText.containsMyanmarScript("မေတ္တာ"))
        #expect(!MyanmarText.containsMyanmarScript("Vipassana"))
    }

    @Test("Bundled dhamma.db passes Burmese substring precision/recall, teacher merge, bios, and archival filtering")
    func bundledCatalogueRegressions() async throws {
        let dbURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/dhamma.db")
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            Issue.record("Bundled dhamma.db not found at \(dbURL.path)")
            return
        }

        let store = try CatalogueStore(databaseURL: dbURL)
        let jotika = try await store.searchMedia(SearchQuery(text: "ဇောတိက", limit: 10))
        let metta = try await store.searchMedia(SearchQuery(text: "မေတ္တာ", limit: 10))
        #expect(jotika.total >= 800)
        #expect(metta.total == 1349)

        let canonTeacher = try await store.teacherDetail(id: 24)
        #expect(canonTeacher != nil)
        #expect(canonTeacher?.talkCount == 2250)

        let rector = try await store.teacherDetail(id: 8)
        #expect(rector?.description?.isEmpty == false)

        let summary = try await store.summary()
        #expect(summary.playableTeacherCount < summary.teacherCount)
        #expect(summary.playableCollectionCount < summary.collectionCount)
    }

    @Test("DhammaLocalization resolves Myanmar and English labels explicitly by locale")
    func explicitLocaleLabels() {
        let myLocale = Locale(identifier: "my")
        let enLocale = Locale(identifier: "en")
        #expect(MediaKind.audio.label(for: enLocale) == "Audio")
        #expect(MediaKind.audio.label(for: myLocale) == "အသံတရား")
        #expect(ThemePreference.light.label(for: myLocale) != ThemePreference.light.label(for: enLocale))
        #expect(SleepTimerOption.minutes(15).label(for: myLocale) == "15 မိနစ်")
        #expect(CloudSyncStatus.disabled.label(for: myLocale) != CloudSyncStatus.disabled.label(for: enLocale))
    }

    @Test("ResumeEntry marks >=98% or final 5s as effectively finished")
    func resumeFinishedDetection() {
        let finishedTail = ResumeEntry(talkId: 1, position: 996, duration: 1000, updatedAt: 10)
        let finishedPercent = ResumeEntry(talkId: 2, position: 98, duration: 100, updatedAt: 10)
        let inProgress = ResumeEntry(talkId: 3, position: 50, duration: 100, updatedAt: 10)
        #expect(finishedTail.isEffectivelyFinished)
        #expect(finishedPercent.isEffectivelyFinished)
        #expect(!inProgress.isEffectivelyFinished)
    }

    @Test("PlaybackController tracks undo-seek targets, sleep timer extension, and Voice Clarity toggle")
    @MainActor
    func playbackFeatures() {
        let controller = PlaybackController()
        controller.seek(to: 120)
        #expect(controller.undoSeekTarget == 0)
        controller.undoLastSeek()
        #expect(controller.currentTime == 0)
        #expect(controller.undoSeekTarget == nil)

        controller.setSleepTimer(.minutes(15))
        let beforeExtend = controller.sleepTimerRemaining ?? 0
        controller.extendSleepTimer(byMinutes: 15)
        let afterExtend = controller.sleepTimerRemaining ?? 0
        #expect(afterExtend > beforeExtend + 800)

        controller.setVoiceClarityEnabled(true)
        #expect(controller.voiceClarityEnabled)
        controller.setVoiceClarityEnabled(false)
        #expect(!controller.voiceClarityEnabled)
        controller.stop()
    }

    @Test("UserStateStore persists completed talks, meditation sessions, and applies remote history deletions")
    func practiceAndHistoryDeleteSync() async throws {
        let store = try UserStateStore(inMemory: true)
        try await store.recordHistory(talkId: 42, playedAt: 1000)
        try await store.markTalkCompleted(talkId: 42, completedAt: 1200)
        let session = MeditationSession(id: "s-1", durationSeconds: 1200, bellIntervalSeconds: 300, talkId: 42, completedAt: 1500)
        try await store.saveMeditationSession(session)

        var snap = try await store.snapshot()
        #expect(snap.completedTalkIDs.contains(42))
        #expect(snap.meditationSessions.count == 1)

        let zoneID = CKRecordZone.ID(zoneName: "DhammaUserState", ownerName: CKCurrentUserDefaultName)
        let historyID = CKRecord.ID(recordName: "History:42", zoneID: zoneID)
        let deleted = await CloudKitRecordMapper.applyRemoteDeletion(historyID, to: store)
        #expect(deleted)

        snap = try await store.snapshot()
        #expect(snap.history.isEmpty)
    }

    @Test("DownloadManager bounds concurrency and reconciles orphaned records and .part files")
    @MainActor
    func downloadConcurrencyAndReconcile() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DhammaEchoDownloadTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = try UserStateStore(inMemory: true)
        try await store.saveDownload(DownloadRecord(talkId: 999, fileName: "missing.mp3", fileSize: 100, createdAt: 1))
        let stalePart = tempDir.appendingPathComponent("talk-999.mp3.part")
        try Data("partial".utf8).write(to: stalePart)

        let manager = DownloadManager(
            store: store,
            downloadsDirectory: tempDir,
            configuration: .ephemeral,
            useBackgroundSession: false,
            maxConcurrentDownloads: 2
        )
        let removed = await manager.reconcileStorage()
        #expect(removed >= 2)
        #expect(!FileManager.default.fileExists(atPath: stalePart.path))

        let talks = (1...4).map { idx in
            Talk(
                id: Int64(idx),
                title: "Talk \(idx)",
                format: "mp3",
                language: "my",
                url: "https://www.dhammadownload.com/MP3Library/mock-\(idx).mp3",
                teacherName: "Sayadaw",
                mediaType: "audio"
            )
        }
        let queued = manager.downloadCollection(talks, existingDownloads: [:])
        #expect(queued == 4)
        #expect(manager.queuedTalkIDs.count == 2)
        manager.cancelAllDownloads()
    }

    @Test("DhammaGlossary searches Pāli, Myanmar, and English terms and matches talk titles")
    func glossaryLookup() {
        #expect(!DhammaGlossary.search("anicca").isEmpty)
        #expect(!DhammaGlossary.search("မေတ္တာ").isEmpty)
        let matches = DhammaGlossary.matchingTerms(in: "ဝိပဿနာ နှင့် မေတ္တာ တရားတော်")
        let ids = Set(matches.map(\.id))
        #expect(ids.contains("vipassana"))
        #expect(ids.contains("metta"))
    }
}
