#if os(macOS)
import DhammaCore
import SwiftUI

struct MenuBarPlayerView: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let talk = model.playback.currentTalk {
                VStack(alignment: .leading, spacing: 2) {
                    Text(talk.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .myanmarScriptSafeLine()
                    Text(talk.teacherName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if model.playback.duration > 0 {
                    ProgressView(value: model.playback.currentTime, total: max(model.playback.duration, 1))
                    HStack {
                        Text(DhammaFormatting.formatDuration(model.playback.currentTime))
                        Spacer()
                        Text(DhammaFormatting.formatDuration(model.playback.duration))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button { model.playback.skip(by: -15) } label: { Image(systemName: "gobackward.15") }
                    Button { model.playback.togglePlayPause() } label: {
                        Image(systemName: model.playback.isPlaying ? "pause.fill" : "play.fill")
                    }
                    Button { model.playback.skip(by: 15) } label: { Image(systemName: "goforward.15") }
                    Spacer()
                    Button {
                        model.addBookmark(talkId: talk.id, position: model.playback.currentTime, note: "Quick marker")
                    } label: {
                        Image(systemName: "bookmark.fill")
                    }
                    .help("Add Bookmark (⌘D)")
                }
                .buttonStyle(.bordered)
            } else {
                Text("Listening room idle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let latest = model.recentTalks.first {
                    Button("Resume Latest") { model.play(talk: latest) }
                        .buttonStyle(.borderedProminent)
                }
            }

            Divider()

            HStack {
                Button("Silent Sitting…") {
                    model.isMeditationPresented = true
                }
                Spacer()
                Button("Show Window") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(12)
        .frame(width: 280)
    }
}
#endif
