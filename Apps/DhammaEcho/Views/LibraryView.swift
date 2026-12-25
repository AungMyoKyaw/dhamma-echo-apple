import DhammaCore
import SwiftUI

struct LibraryView: View {
    @Bindable var model: AppModel
    @State private var segment: LibrarySegment = .favorites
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
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(palette.paper)

            Divider().overlay(palette.rule)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch segment {
                    case .favorites:
                        favoritesContent(palette: palette)
                    case .history:
                        historyContent(palette: palette)
                    case .downloads:
                        downloadsContent(palette: palette)
                    case .queue:
                        queueContent(palette: palette)
                    }
                }
                .padding(16)
                .frame(maxWidth: 1160, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(palette.paper)
        }
        .navigationTitle("Library")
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

    private func shortSegmentLabel(_ item: LibrarySegment) -> String {
        switch item {
        case .favorites: "Favorites"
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
            BaganEmptyCard(
                icon: "list.bullet",
                title: "Up Next queue is empty",
                message: "Add talks from Explore, Teachers, or Collections to build a quiet listening session."
            )
        } else {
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

            List {
                ForEach(Array(model.queueTalks.enumerated()), id: \.element.id) { index, talk in
                    HStack(spacing: 8) {
                        TalkRowView(talk: talk, model: model, trackNumber: index + 1)
                        Button {
                            model.removeFromQueue(at: IndexSet(integer: index))
                        } label: {
                            Image(systemName: "xmark.circle")
                                .font(.callout)
                                .foregroundStyle(palette.inkSubtle)
                                .frame(minWidth: 36, minHeight: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Remove from queue")
                        .accessibilityLabel("Remove \(talk.displayTitle) from queue")
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                .onMove { source, destination in
                    model.moveQueue(from: source, to: destination)
                }
                .onDelete { offsets in
                    model.removeFromQueue(at: offsets)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(minHeight: CGFloat(max(model.queueTalks.count, 1)) * 78)
        }
    }
}
