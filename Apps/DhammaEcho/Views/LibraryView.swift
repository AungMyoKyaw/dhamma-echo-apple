import DhammaCore
import SwiftUI

struct LibraryView: View {
    @Bindable var model: AppModel
    @State private var segment: LibrarySegment = .favorites
    @State private var bookmarkFilter = ""
    @State private var showClearHistoryConfirm = false
    @State private var showClearQueueConfirm = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(spacing: 0) {
            Picker("Library Section", selection: $segment) {
                ForEach(LibrarySegment.allCases) { item in
                    Text(shortSegmentLabel(item)).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .background(palette.paper)

            Divider().overlay(palette.rule)

            if segment == .queue {
                queueContent(palette: palette)
                    .background(palette.paper)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch segment {
                        case .favorites:
                            favoritesContent(palette: palette)
                        case .bookmarks:
                            bookmarksContent(palette: palette)
                        case .history:
                            historyContent(palette: palette)
                        case .downloads:
                            downloadsContent(palette: palette)
                        case .queue:
                            EmptyView()
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 1160, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .background(palette.paper)
            }
        }
        .navigationTitle("Library")
        .toolbar {
            #if os(iOS)
            if segment == .queue && !model.queueTalks.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                }
            }
            #endif
        }
        .onAppear { consumePendingSegment() }
        .onChange(of: model.pendingLibrarySegment) { _, _ in consumePendingSegment() }
        .confirmationDialog(
            "Clear Listening History?",
            isPresented: $showClearHistoryConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) { model.clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes your recent listening log across synced devices.")
        }
        .confirmationDialog(
            "Clear Up Next Queue?",
            isPresented: $showClearQueueConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear Queue", role: .destructive) { model.clearQueue() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func consumePendingSegment() {
        if let pending = model.pendingLibrarySegment {
            segment = pending
            model.pendingLibrarySegment = nil
        }
    }

    private func shortSegmentLabel(_ item: LibrarySegment) -> LocalizedStringKey {
        switch item {
        case .favorites: "Favorites"
        case .bookmarks: "Bookmarks"
        case .history: "History"
        case .downloads: "Offline"
        case .queue: "Queue"
        }
    }

    @ViewBuilder
    private func favoritesContent(palette: BaganTheme.Palette) -> some View {
        if model.favoriteTalks.isEmpty {
            BaganEmptyCard(
                icon: "heart",
                title: "No favorites yet",
                message: "Tap the heart on any talk to keep it close across your Mac, iPhone, and Watch.",
                actionTitle: "Browse Explore"
            ) {
                model.openExplore(kind: .all)
            }
        } else {
            HStack {
                Text("\(model.favoriteTalks.count) favorite talks")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(palette.inkMuted)
                Spacer()
                Button {
                    model.playCollection(model.favoriteTalks)
                } label: {
                    Label("Play All", systemImage: "play.fill")
                }
                .buttonStyle(BaganSecondaryButtonStyle(compact: true))
            }

            LazyVStack(spacing: 8) {
                ForEach(model.favoriteTalks) { talk in
                    TalkRowView(talk: talk, model: model)
                }
            }
        }
    }

    @ViewBuilder
    private func bookmarksContent(palette: BaganTheme.Palette) -> some View {
        let query = bookmarkFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = model.userState.bookmarks.filter { bm in
            guard !query.isEmpty else { return true }
            let talkTitle = model.bookmarkedTalks[bm.talkId]?.displayTitle.lowercased() ?? ""
            let teacher = model.bookmarkedTalks[bm.talkId]?.teacherName.lowercased() ?? ""
            return bm.note.lowercased().contains(query) || talkTitle.contains(query) || teacher.contains(query)
        }
        let grouped = Dictionary(grouping: filtered, by: \.talkId)
        let sortedTalkIDs = grouped.keys.sorted { lhs, rhs in
            let lTime = grouped[lhs]?.first?.createdAt ?? 0
            let rTime = grouped[rhs]?.first?.createdAt ?? 0
            return lTime > rTime
        }

        if model.userState.bookmarks.isEmpty {
            BaganEmptyCard(
                icon: "bookmark",
                title: "No study bookmarks yet",
                message: "Save timestamp markers from Now Playing or page markers from any PDF manuscript."
            )
        } else {
            BaganInlineFilterField(placeholder: "Filter bookmarks or talks…", text: $bookmarkFilter)

            if sortedTalkIDs.isEmpty {
                BaganEmptyCard(
                    icon: "magnifyingglass",
                    title: "No matching bookmarks",
                    message: "No saved markers matched \"\(bookmarkFilter)\"."
                )
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(sortedTalkIDs, id: \.self) { talkId in
                        let talk = model.bookmarkedTalks[talkId]
                        let items = grouped[talkId] ?? []
                        bookmarkGroupCard(talkId: talkId, talk: talk, items: items, palette: palette)
                    }
                }
            }
        }
    }

    private func bookmarkGroupCard(
        talkId: Int64,
        talk: Talk?,
        items: [StudyBookmark],
        palette: BaganTheme.Palette
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(talk?.displayTitle ?? "Talk #\(talkId)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                if let teacher = talk?.teacherName {
                    Text(teacher)
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                }
            }
            ForEach(items) { bookmark in
                HStack(spacing: 10) {
                    Button {
                        jumpToBookmark(bookmark, talk: talk)
                    } label: {
                        HStack(spacing: 8) {
                            Text(bookmark.pageIndex.map { "p.\($0 + 1)" } ?? DhammaFormatting.formatDuration(bookmark.position))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.lacquer)
                            Text(bookmark.note.isEmpty ? "Saved marker" : bookmark.note)
                                .font(.subheadline)
                                .foregroundStyle(palette.ink)
                                .lineLimit(2)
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
                .background(palette.surfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(14)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.rule, lineWidth: 1))
    }

    private func jumpToBookmark(_ bookmark: StudyBookmark, talk: Talk?) {
        guard let talk else { return }
        if talk.isEbook {
            if let page = bookmark.pageIndex {
                model.savePDFPage(talkId: talk.id, pageIndex: page)
            }
            model.openEbook(talk)
        } else {
            model.play(talk: talk)
            model.playback.seek(to: bookmark.position)
            model.isNowPlayingPresented = true
        }
    }

    @ViewBuilder
    private func historyContent(palette: BaganTheme.Palette) -> some View {
        if model.recentTalks.isEmpty {
            BaganEmptyCard(
                icon: "clock.arrow.circlepath",
                title: "No recent listening",
                message: "Talks you play appear here automatically so you can resume right where you left off."
            )
        } else {
            HStack {
                Text("\(model.recentTalks.count) recent talks")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(palette.inkMuted)
                Spacer()
                Button("Clear History", role: .destructive) {
                    showClearHistoryConfirm = true
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.danger)
                .buttonStyle(.plain)
            }

            LazyVStack(spacing: 8) {
                ForEach(model.recentTalks) { talk in
                    TalkRowView(talk: talk, model: model)
                }
            }
        }
    }

    @ViewBuilder
    private func downloadsContent(palette: BaganTheme.Palette) -> some View {
        let totalBytes = model.downloadManager.totalDownloadedBytes(records: model.userState.downloads)

        if model.downloadedTalks.isEmpty {
            BaganEmptyCard(
                icon: "arrow.down.circle",
                title: "No offline downloads",
                message: "Download MP3 talks or PDF eBooks to listen or read offline. Downloads stay local to this device."
            )
        } else {
            HStack {
                Label(
                    "\(model.downloadedTalks.count) files · \(DhammaFormatting.formatBytes(totalBytes)) on device",
                    systemImage: "internaldrive"
                )
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(palette.sage)
                Spacer()
            }

            LazyVStack(spacing: 8) {
                ForEach(model.downloadedTalks) { talk in
                    VStack(alignment: .trailing, spacing: 4) {
                        TalkRowView(talk: talk, model: model)
                        #if os(iOS)
                        if talk.formatLowercased == "mp3" {
                            watchTransferBadge(for: talk, palette: palette)
                        }
                        #endif
                    }
                }
            }
        }
    }

    #if os(iOS)
    @ViewBuilder
    private func watchTransferBadge(for talk: Talk, palette: BaganTheme.Palette) -> some View {
        if let progress = model.watchBridge.activeTransferProgress[talk.id] {
            HStack(spacing: 6) {
                ProgressView(value: progress)
                    .frame(width: 80)
                    .tint(palette.lacquer)
                Text("Sending to Watch…")
                    .font(.caption2)
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.trailing, 8)
        } else if model.watchBridge.transferredTalkIDs.contains(talk.id) {
            Label("On Apple Watch", systemImage: "applewatch.radiowaves.left.and.right")
                .font(.caption2)
                .foregroundStyle(palette.sage)
                .padding(.trailing, 8)
        } else {
            Button {
                model.sendToWatch(talk: talk)
            } label: {
                Label("Send to Apple Watch", systemImage: "applewatch")
                    .font(.caption2.weight(.medium))
            }
            .buttonStyle(.borderless)
            .tint(palette.lacquer)
            .padding(.trailing, 8)
        }
    }
    #endif

    @ViewBuilder
    private func queueContent(palette: BaganTheme.Palette) -> some View {
        if model.queueTalks.isEmpty {
            ScrollView {
                BaganEmptyCard(
                    icon: "list.bullet",
                    title: "Up Next queue is empty",
                    message: "Add talks from Explore, Teachers, or Collections to build a quiet listening session."
                )
                .padding(16)
                .frame(maxWidth: 1160)
                .frame(maxWidth: .infinity)
            }
        } else {
            List {
                Section {
                    HStack(spacing: 12) {
                        Text("\(model.queueTalks.count) talks up next")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(palette.inkMuted)
                        Spacer()
                        Button {
                            model.playCollection(model.queueTalks)
                        } label: {
                            Label("Play Queue", systemImage: "play.fill")
                        }
                        .buttonStyle(BaganSecondaryButtonStyle(compact: true))

                        Button("Clear", role: .destructive) {
                            showClearQueueConfirm = true
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.danger)
                        .buttonStyle(.plain)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                    ForEach(Array(model.queueTalks.enumerated()), id: \.element.id) { index, talk in
                        TalkRowView(talk: talk, model: model, trackNumber: index + 1)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    model.removeFromQueue(at: IndexSet(integer: index))
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                    }
                    .onMove { source, destination in
                        model.moveQueue(from: source, to: destination)
                    }
                    .onDelete { offsets in
                        model.removeFromQueue(at: offsets)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}
