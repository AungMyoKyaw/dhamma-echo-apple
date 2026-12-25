import DhammaCore
import SwiftUI

struct CollectionsView: View {
    @Bindable var model: AppModel
    @State private var searchText = ""
    @State private var sortOrder: CollectionSortOrder = .featured
    @State private var page: CollectionPage = .empty
    @State private var isLoading = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(spacing: 0) {
            sortBar(palette: palette)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(palette.paper)

            Divider().overlay(palette.rule)

            ScrollView {
                if isLoading && page.items.isEmpty {
                    ProgressView("Loading collections…")
                        .padding(.vertical, 48)
                } else if page.items.isEmpty {
                    BaganEmptyCard(
                        icon: "square.stack",
                        title: "No collections matched",
                        message: "No collections matched \"\(searchText)\".",
                        actionTitle: "Clear Search"
                    ) {
                        searchText = ""
                    }
                    .padding(20)
                } else {
                    LazyVStack(spacing: 8) {
                        HStack {
                            Text("\(DhammaFormatting.formatNumber(page.total)) collections")
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(palette.inkMuted)
                            Spacer()
                            if page.items.count < page.total {
                                Text("Showing \(DhammaFormatting.formatNumber(page.items.count))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(palette.inkSubtle)
                            }
                        }
                        .padding(.bottom, 4)

                        ForEach(page.items) { collection in
                            NavigationLink(value: collection) {
                                CollectionRowCard(collection: collection)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if collection.id == page.items.last?.id,
                                   page.items.count < page.total,
                                   !isLoading {
                                    Task { await loadCollections(reset: false) }
                                }
                            }
                        }

                        if page.items.count < page.total {
                            Button {
                                Task { await loadCollections(reset: false) }
                            } label: {
                                if isLoading {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Load More")
                                }
                            }
                            .buttonStyle(BaganSecondaryButtonStyle())
                            .padding(.vertical, 12)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 1160)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(palette.paper)
        }
        .navigationTitle("Collections")
        .searchable(text: $searchText, prompt: "Filter collections or teachers")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sort Collections", selection: $sortOrder) {
                        ForEach(CollectionSortOrder.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
            }
        }
        .task(id: querySignature) {
            await loadCollections(reset: true)
        }
    }

    private var querySignature: String {
        "\(searchText)|\(sortOrder.rawValue)"
    }

    private func sortBar(palette: BaganTheme.Palette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CollectionSortOrder.allCases) { option in
                    let isSelected = sortOrder == option
                    Button {
                        sortOrder = option
                    } label: {
                        HStack(spacing: 5) {
                            if option == .featured {
                                Image(systemName: "star.fill")
                                    .font(.caption2)
                            }
                            Text(option.label)
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            isSelected ? palette.lacquer : palette.surface,
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? palette.onLacquer : palette.inkMuted)
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? palette.lacquer : palette.rule, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 1160, alignment: .leading)
        }
    }

    private func loadCollections(reset: Bool) async {
        guard let catalogue = model.catalogue else { return }
        isLoading = true
        let offset = reset ? 0 : page.items.count
        let result = (try? await catalogue.collectionsPage(
            filter: searchText.isEmpty ? nil : searchText,
            sort: sortOrder,
            limit: 120,
            offset: offset
        )) ?? .empty
        if reset {
            page = result
        } else {
            page = CollectionPage(items: page.items + result.items, total: result.total)
        }
        isLoading = false
    }
}

private struct CollectionRowCard: View {
    let collection: CollectionSummary
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        HStack(spacing: 12) {
            Image(systemName: "square.stack.fill")
                .font(.title3)
                .foregroundStyle(palette.gold)
                .frame(width: 38, height: 38)
                .background(palette.goldSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(collection.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.ink)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    if collection.isFeaturedTeacher {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(palette.gold)
                    }
                    Text(collection.teacherName)
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                }
            }

            Spacer()

            Text("\(DhammaFormatting.formatNumber(collection.talkCount))")
                .font(.caption.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(palette.surfaceSoft, in: Capsule())
                .foregroundStyle(palette.inkMuted)

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(isHovered ? palette.lacquer : palette.inkSubtle)
        }
        .padding(13)
        .background(
            isHovered ? palette.surfaceSoft : palette.surface,
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    collection.isFeaturedTeacher ? palette.gold.opacity(isHovered ? 0.65 : 0.45) : palette.rule,
                    lineWidth: 1
                )
        )
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        #endif
    }
}

struct CollectionDetailView: View {
    let collectionId: Int64
    @Bindable var model: AppModel
    @State private var detail: CollectionDetail?
    @State private var trackFilter = ""
    @State private var isLoading = true

    @Environment(\.colorScheme) private var colorScheme

    private var filteredTracks: [Talk] {
        guard let detail else { return [] }
        let query = trackFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return detail.tracks }
        return detail.tracks.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(query)
                || $0.title.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        ScrollView {
            if isLoading {
                ProgressView("Loading collection…")
                    .padding(.vertical, 48)
            } else if let detail {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(detail.name)
                            .font(BaganTheme.displayFont(size: 23))
                            .foregroundStyle(palette.ink)
                            .lineSpacing(3)
                        Text("\(detail.teacherName) · \(DhammaFormatting.formatNumber(detail.talkCount)) talks")
                            .font(.subheadline)
                            .foregroundStyle(palette.inkMuted)
                        if let desc = detail.description, !desc.isEmpty {
                            Text(desc)
                                .font(.caption)
                                .foregroundStyle(palette.inkSubtle)
                                .lineSpacing(3)
                        }

                        HStack(spacing: 10) {
                            Button {
                                model.playCollection(detail.tracks)
                            } label: {
                                Label("Play All", systemImage: "play.fill")
                            }
                            .buttonStyle(BaganPrimaryButtonStyle(compact: true))

                            Button {
                                model.enqueueAll(detail.tracks)
                            } label: {
                                Label("Add All to Queue", systemImage: "text.append")
                            }
                            .buttonStyle(BaganSecondaryButtonStyle(compact: true))

                            let isBatchDownloading = model.downloadManager.isDownloadingAny(in: detail.tracks)
                            Button {
                                if isBatchDownloading {
                                    for track in detail.tracks {
                                        model.downloadManager.cancelDownload(talkId: track.id)
                                    }
                                    model.showToast("Cancelled collection downloads.")
                                } else {
                                    let count = model.downloadManager.downloadCollection(
                                        detail.tracks,
                                        existingDownloads: model.userState.downloads
                                    )
                                    model.showToast(
                                        count > 0
                                            ? "Downloading \(count) talks for offline listening…"
                                            : "Collection already downloaded."
                                    )
                                }
                            } label: {
                                Label(
                                    isBatchDownloading ? "Cancel Downloads" : "Download Collection",
                                    systemImage: isBatchDownloading ? "xmark.circle" : "arrow.down.circle"
                                )
                            }
                            .buttonStyle(BaganSecondaryButtonStyle(compact: true))
                        }
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(palette.rule, lineWidth: 1)
                    )

                    if detail.tracks.count > 12 {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption)
                                .foregroundStyle(palette.inkSubtle)
                            TextField("Filter talks in collection…", text: $trackFilter)
                                .textFieldStyle(.plain)
                                .font(.subheadline)
                            if !trackFilter.isEmpty {
                                Button { trackFilter = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(palette.inkSubtle)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(palette.rule, lineWidth: 1)
                        )
                    }

                    LazyVStack(spacing: 8) {
                        ForEach(Array(filteredTracks.enumerated()), id: \.element.id) { index, talk in
                            TalkRowView(talk: talk, model: model, trackNumber: index + 1)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 1160, alignment: .leading)
                .frame(maxWidth: .infinity)
            } else {
                BaganEmptyCard(
                    icon: "square.stack.3d.up.slash",
                    title: "Collection unavailable",
                    message: "This collection could not be found in the catalogue."
                )
                .padding(20)
            }
        }
        .background(palette.paper)
        .navigationTitle(detail?.name ?? "Collection")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: collectionId) {
            isLoading = true
            detail = try? await model.catalogue?.collectionDetail(id: collectionId)
            isLoading = false
        }
    }
}
