import DhammaCore
import SwiftUI

struct InspectorSidebarView: View {
    @Bindable var model: AppModel
    @State private var selectedTab = 0
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(spacing: 0) {
            Picker("Inspector", selection: $selectedTab) {
                Text("Bookmarks").tag(0)
                Text("Study").tag(1)
                Text("Queue").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(12)

            Divider().overlay(palette.rule)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch selectedTab {
                    case 0:
                        bookmarksTab(palette: palette)
                    case 1:
                        TranscriptGlossaryView(talk: model.playback.currentTalk, model: model)
                    default:
                        queueTab(palette: palette)
                    }
                }
                .padding(12)
            }
        }
        .background(palette.paper)
    }

    @ViewBuilder
    private func bookmarksTab(palette: BaganTheme.Palette) -> some View {
        if let talk = model.playback.currentTalk {
            StudyBookmarksSection(
                talkId: talk.id,
                currentPosition: model.playback.currentTime,
                currentPageIndex: nil,
                model: model
            ) { bookmark in
                model.playback.seek(to: bookmark.position)
            }
        } else {
            Text("Play a talk to save and jump between study bookmarks.")
                .font(.caption)
                .foregroundStyle(palette.inkMuted)
        }
    }

    @ViewBuilder
    private func queueTab(palette: BaganTheme.Palette) -> some View {
        if model.queueTalks.isEmpty {
            Text("Up Next queue is empty.")
                .font(.caption)
                .foregroundStyle(palette.inkMuted)
        } else {
            ForEach(Array(model.queueTalks.enumerated()), id: \.element.id) { index, talk in
                Button {
                    model.playFromQueue(at: index)
                } label: {
                    HStack(spacing: 8) {
                        Text("\(index + 1)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.inkSubtle)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(talk.displayTitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                                .myanmarScriptSafeLine()
                            Text(talk.teacherName)
                                .font(.caption2)
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(8)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.rule, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
