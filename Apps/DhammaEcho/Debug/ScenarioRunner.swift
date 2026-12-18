#if DEBUG
import CoreGraphics
import CoreText
import DhammaCore
import Foundation

private struct ResumeSeed {
    let talkId: Int64
    let position: Double
    let duration: Double
}

private struct OfflineSeed {
    let talkId: Int64
    let fileName: String
    let fileSize: Int64
}

@MainActor
enum ScenarioRunner {
    static var currentScenarioID: String? {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--scenario"), idx + 1 < args.count {
            return args[idx + 1]
        }
        return ProcessInfo.processInfo.environment["DHAMMA_SCENARIO"]
    }

    static func apply(scenarioID: String, to model: AppModel) async {
        let isDark = scenarioID.hasSuffix("-dark")
        let isEmptyState = scenarioID.contains("first-launch-empty")

        var settings = PlaybackSettings(
            playbackRate: 1.25,
            browseLimit: 100,
            theme: isDark ? .dark : .light,
            volume: 0.82,
            muted: false,
            repeatMode: .all,
            iCloudSyncEnabled: true
        )
        if isEmptyState {
            settings.playbackRate = 1.0
            settings.repeatMode = .off
        }
        try? await model.stateStore.saveSettings(settings)
        model.playback.applySettings(settings)
        model.syncManager.configureScenarioPreview(status: .synced(Date().addingTimeInterval(-120)))

        if !isEmptyState {
            await seedRichUserLibrary(model: model)
        } else {
            await model.refreshUserState()
            model.playback.configureScenarioPreview(talk: nil, isPlaying: false)
        }

        await routeScenario(scenarioID: scenarioID, model: model)
    }

    private static func seedRichUserLibrary(model: AppModel) async {
        let nowSec = Int64(Date().timeIntervalSince1970)
        let recentIDs: [Int64] = [7283, 20099, 2576, 15183, 29328, 7284]
        let favoriteIDs: [Int64] = [7283, 20099, 2576, 15183, 7279]
        let queueIDs: [Int64] = [7284, 20100, 2577, 15184]

        for (offset, talkId) in recentIDs.enumerated() {
            try? await model.stateStore.recordHistory(talkId: talkId, playedAt: nowSec - Int64(offset * 3600))
        }
        for (offset, talkId) in favoriteIDs.enumerated() {
            let entry = FavoriteEntry(talkId: talkId, addedAt: nowSec - Int64(offset * 1800))
            try? await model.stateStore.upsertFavorite(entry)
        }
        try? await model.stateStore.setQueue(queueIDs)

        let resumeEntries: [ResumeSeed] = [
            ResumeSeed(talkId: 7283, position: 1122, duration: 2895),
            ResumeSeed(talkId: 20099, position: 845, duration: 2640),
            ResumeSeed(talkId: 2576, position: 1620, duration: 3420),
            ResumeSeed(talkId: 15183, position: 410, duration: 2190)
        ]
        for item in resumeEntries {
            let entry = ResumeEntry(
                talkId: item.talkId,
                position: item.position,
                duration: item.duration,
                updatedAt: nowSec - 90
            )
            try? await model.stateStore.saveResume(entry)
        }

        await seedOfflineFiles(nowSec: nowSec, model: model)
        await model.refreshUserState()

        if let activeTalk = (try? await model.catalogue?.talk(id: 7283)) ?? model.recentTalks.first {
            model.playback.configureScenarioPreview(
                talk: activeTalk,
                isPlaying: true,
                currentTime: 1122,
                duration: 2895,
                rate: 1.25,
                repeatMode: .all,
                sleepOption: .minutes(30),
                sleepRemaining: 1694
            )
        }

        model.watchBridge.configureScenarioPreview(
            syncedSnapshot: .empty,
            localWatchTracks: [],
            transferredTalkIDs: [7283],
            activeTransferProgress: [:]
        )
    }

    private static func seedOfflineFiles(nowSec: Int64, model: AppModel) async {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DhammaEchoScenarioDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let offlineSpecs: [OfflineSeed] = [
            OfflineSeed(talkId: 7283, fileName: "talk-7283.mp3", fileSize: 18_450_200),
            OfflineSeed(talkId: 20099, fileName: "talk-20099.mp3", fileSize: 22_140_800),
            OfflineSeed(talkId: 2576, fileName: "talk-2576.mp3", fileSize: 26_810_400),
            OfflineSeed(talkId: 7279, fileName: "talk-7279.pdf", fileSize: 4_320_100)
        ]
        for (idx, spec) in offlineSpecs.enumerated() {
            let fileURL = dir.appendingPathComponent(spec.fileName)
            if spec.fileName.hasSuffix(".pdf") {
                writeSampleManuscriptPDF(to: fileURL)
            } else {
                FileManager.default.createFile(atPath: fileURL.path, contents: nil)
                if let handle = try? FileHandle(forWritingTo: fileURL) {
                    try? handle.truncate(atOffset: UInt64(spec.fileSize))
                    try? handle.close()
                }
            }
            let record = DownloadRecord(
                talkId: spec.talkId,
                fileName: spec.fileName,
                fileSize: spec.fileSize,
                createdAt: nowSec - Int64(idx * 600)
            )
            try? await model.stateStore.saveDownload(record)
        }
    }

    private static func routeScenario(scenarioID: String, model: AppModel) async {
        if scenarioID.contains("explore-") {
            applyExploreScenario(scenarioID: scenarioID, model: model)
        } else if scenarioID.contains("teachers-") {
            model.selectedRoute = .teachers
            model.scenarioTeachersFeaturedOnly = scenarioID.contains("featured")
        } else if scenarioID.contains("teacher-detail") {
            let list = (try? await model.catalogue?.featuredTeachers()) ?? []
            if let rector = list.first(where: { $0.id == 8 }) ?? list.first {
                model.scenarioTeacherDestination = rector
            }
        } else if scenarioID.contains("collections-") {
            model.selectedRoute = .collections
        } else if scenarioID.contains("collection-detail") {
            let page = try? await model.catalogue?.collectionsPage(filter: "Kuala Kubu", sort: .featured, limit: 5, offset: 0)
            if let target = page?.items.first {
                model.scenarioCollectionDestination = target
            }
        } else if scenarioID.contains("library-") {
            applyLibraryScenario(scenarioID: scenarioID, model: model)
        } else {
            await applyModalOrSettingsScenario(scenarioID: scenarioID, model: model)
        }
    }

    private static func applyExploreScenario(scenarioID: String, model: AppModel) {
        model.selectedRoute = .explore
        if scenarioID.contains("ebooks") {
            model.pendingExploreKind = .ebook
        } else if scenarioID.contains("video") {
            model.pendingExploreKind = .video
        } else if scenarioID.contains("audio") {
            model.pendingExploreKind = .audio
            model.scenarioExplorePlayableOnly = true
        } else {
            model.pendingExploreKind = .all
            model.scenarioExplorePlayableOnly = true
        }
    }

    private static func applyLibraryScenario(scenarioID: String, model: AppModel) {
        model.selectedRoute = .library
        if scenarioID.contains("history") {
            model.pendingLibrarySegment = .history
        } else if scenarioID.contains("offline") {
            model.pendingLibrarySegment = .downloads
        } else if scenarioID.contains("queue") {
            model.pendingLibrarySegment = .queue
        } else {
            model.pendingLibrarySegment = .favorites
        }
    }

    private static func applyModalOrSettingsScenario(scenarioID: String, model: AppModel) async {
        #if os(macOS)
        let delaySheet = ScenarioMacCapturer.captureOutputPath != nil
        #else
        let delaySheet = false
        #endif

        if scenarioID.contains("now-playing-sheet") {
            model.selectedRoute = .home
            if !delaySheet { model.isNowPlayingPresented = true }
        } else if scenarioID.contains("quick-jump") {
            model.selectedRoute = .home
            model.scenarioQuickJumpQuery = "Abhidhamma"
            if !delaySheet { model.isQuickJumpPresented = true }
        } else if scenarioID.contains("pdf-manuscript") {
            model.selectedRoute = .home
            if !delaySheet { await presentSamplePDF(on: model) }
        } else if scenarioID.contains("settings") {
            model.selectedRoute = .settings
            model.scenarioOpenMobileSettings = true
        } else {
            model.selectedRoute = .home
        }
    }

    static func presentSamplePDF(on model: AppModel) async {
        let pdfURL = FileManager.default.temporaryDirectory.appendingPathComponent("dhamma-manuscript-preview.pdf")
        writeSampleManuscriptPDF(to: pdfURL)
        if let pdfTalk = try? await model.catalogue?.talk(id: 7279) {
            model.activePDFTalk = pdfTalk
            model.activePDFURL = pdfURL
        }
    }

    static func writeSampleManuscriptPDF(to url: URL) {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }

        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(red: 0.98, green: 0.97, blue: 0.95, alpha: 1.0))
        ctx.fill(box)
        ctx.setStrokeColor(CGColor(red: 0.70, green: 0.29, blue: 0.17, alpha: 0.55))
        ctx.setLineWidth(1.5)
        ctx.stroke(box.insetBy(dx: 38, dy: 38))

        let bodyText = """
        DHAMMA ECHO · BAGAN MANUSCRIPT EDITION

        မိုးကုတ်ဆရာတော်ဘုရားကြီး၏ ထေရုပ္ပတိ နှင့် ဝိပဿနာ ကျင့်စဉ်
        Venerable Mogok Sayadaw — Vipassana Contemplation & Dependent Origination

        1. Foundations of Mindful Observation (Cittanupassana)
        Observe the arising and passing away of every mental state without clinging
        or aversion. When mindfulness recognizes impermanence (Anicca) directly in
        the present moment, craving ceases at its root and wisdom matures naturally.

        2. Paticcasamuppada — Breaking the Wheel of Becoming
        Feeling (Vedana) conditions Craving (Tanha) only when Ignorance obscures
        impermanence. Through steady Vipassana insight, Vedana ends in Knowing
        rather than Tanha — extinguishing the fires of dukkha here and now.

        3. Daily Listening & Contemplation Practice
        • Listen attentively to the Dhamma discourse in a quiet room.
        • Apply direct contemplation to breathing, feeling, and mind states.
        • Keep teachings accessible offline for silent retreat and travel.
        """

        let font = CTFontCreateWithName("Georgia" as CFString, 15.0, nil)
        let styleSettings: [CTParagraphStyleSetting] = []
        let paragraphStyle = CTParagraphStyleCreate(styleSettings, 0)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(red: 0.11, green: 0.10, blue: 0.09, alpha: 1.0),
            kCTParagraphStyleAttributeName: paragraphStyle
        ]
        if let attrStr = CFAttributedStringCreate(nil, bodyText as CFString, attrs as CFDictionary) {
            let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
            let path = CGPath(rect: box.insetBy(dx: 64, dy: 72), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
            CTFrameDraw(frame, ctx)
        }
        ctx.endPDFPage()
        ctx.closePDF()
    }
}
#endif
