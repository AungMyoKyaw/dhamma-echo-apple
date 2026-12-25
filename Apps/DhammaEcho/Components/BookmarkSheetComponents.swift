import DhammaCore
import SwiftUI

/// Compact inline bookmark creator and list for audio talks (`NowPlayingSheetView`)
/// and PDF manuscripts (`PDFReaderSheetView`).
struct StudyBookmarksSection: View {
    let talkId: Int64
    let currentPosition: Double
    let currentPageIndex: Int?
    @Bindable var model: AppModel
    var onJump: (StudyBookmark) -> Void

    @State private var noteText = ""
    @Environment(\.colorScheme) private var colorScheme

    private var bookmarks: [StudyBookmark] {
        model.userState.bookmarks.filter { $0.talkId == talkId }
    }

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Bookmarks")
                    .font(BaganTheme.headingFont(size: 17))
                    .foregroundStyle(palette.ink)
                Spacer()
                Text(bookmarkLabel)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(palette.inkSubtle)
            }

            HStack(spacing: 8) {
                TextField("Add a short note…", text: $noteText)
                    .textFieldStyle(.roundedBorder)
                    .font(.subheadline)

                Button {
                    model.addBookmark(
                        talkId: talkId,
                        position: currentPosition,
                        pageIndex: currentPageIndex,
                        note: noteText
                    )
                    noteText = ""
                } label: {
                    Label("Save", systemImage: "bookmark.fill")
                }
                .buttonStyle(BaganPrimaryButtonStyle(compact: true))
            }

            if !bookmarks.isEmpty {
                VStack(spacing: 6) {
                    ForEach(bookmarks) { bookmark in
                        HStack(spacing: 10) {
                            Button {
                                onJump(bookmark)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(markerText(for: bookmark))
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(palette.lacquer)
                                    Text(bookmark.note.isEmpty ? "Saved marker" : bookmark.note)
                                        .font(.subheadline)
                                        .foregroundStyle(palette.ink)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                model.deleteBookmark(id: bookmark.id)
                            } label: {
                                #if os(iOS)
                                let hit: CGFloat = 44
                                #else
                                let hit: CGFloat = 32
                                #endif
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(palette.inkSubtle)
                                    .frame(minWidth: hit, minHeight: hit)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete bookmark")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(palette.rule, lineWidth: 1)
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bookmarkLabel: String {
        if let currentPageIndex {
            return "Page \(currentPageIndex + 1)"
        }
        return DhammaFormatting.formatDuration(currentPosition)
    }

    private func markerText(for bookmark: StudyBookmark) -> String {
        if let page = bookmark.pageIndex {
            return "p.\(page + 1)"
        }
        return DhammaFormatting.formatDuration(bookmark.position)
    }
}
