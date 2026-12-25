import Foundation
import Testing
@testable import DhammaCore

@Suite("PlaybackController")
struct PlaybackControllerTests {
    @Test("Rejects unapproved file:/// URLs without starting playback")
    @MainActor
    func rejectsFileScheme() {
        let controller = PlaybackController()
        let badTalk = Talk(
            id: 38824,
            title: "Broken Local Row",
            format: "mp4",
            language: "my",
            url: "file:///X:/final/MP4Library/broken.mp4",
            teacherName: "Unknown",
            mediaType: "video"
        )
        #expect(!badTalk.isPlayableNatively)
        controller.play(talk: badTalk, localFileURL: nil)
        #expect(!controller.isPlaying)
        #expect(controller.errorMessage != nil)
    }

    @Test("Scenario preview keeps isPlaying true without KVO override and sleep timer toggles cleanly")
    @MainActor
    func scenarioPreviewAndSleepTimer() {
        let controller = PlaybackController()
        let talk = Talk(
            id: 7283,
            title: "Vipassana Discourse",
            format: "mp3",
            language: "my",
            url: "https://www.dhammadownload.com/MP3Library/test.mp3",
            teacherName: "Mogok Sayadaw",
            mediaType: "audio"
        )
        controller.configureScenarioPreview(talk: talk, isPlaying: true, currentTime: 120, duration: 600)
        #expect(controller.isPlaying)
        #expect(controller.currentTime == 120)

        controller.setSleepTimer(.minutes(15))
        #expect(controller.sleepTimerOption == .minutes(15))
        #expect(controller.sleepTimerRemaining != nil)

        controller.setSleepTimer(.endOfTrack)
        #expect(controller.sleepTimerOption == .endOfTrack)
        #expect(controller.sleepTimerRemaining == nil)

        controller.setSleepTimer(.off)
        #expect(controller.sleepTimerOption == .off)
    }

    @Test("NowPlayingArtworkProvider produces fallback artwork emblem when teacher portrait is absent")
    @MainActor
    func fallbackArtwork() {
        let artwork = NowPlayingArtworkProvider.artwork(for: -999_999)
        #expect(artwork != nil)
    }
}
