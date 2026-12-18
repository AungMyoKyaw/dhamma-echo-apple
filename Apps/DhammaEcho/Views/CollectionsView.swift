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
                                .font(.caption.monospacedDigit())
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
                            collectionRow(collection, palette: palette)
                        }

                        if page.items.count < page.total {
                            Button {
                                Task { await loadCollections(reset: false) }
                            } label: {
                                if isLoading {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Text("Load More")
                                        .font(.subheadline.weight(.medium))
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(palette.lacquer)
                            .padding(.vertical, 12)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 1200)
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
                        .foregroundStyle(isSelected ? Color.white : palette.inkMuted)
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? palette.lacquer : palette.rule, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 1200, alignment: .leading)
        }
    }

    private func collectionRow(_ collection: CollectionSummary, palette: BaganTheme.Palette) -> some View {
        NavigationLink(value: collection) {
            HStack(spacing: 12) {
                Image(systemName: "square.stack.fill")
                    .font(.title3)
                    .foregroundStyle(palette.gold)
                    .frame(width: 36, height: 36)
                    .background(palette.goldSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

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
                    .foregroundStyle(palette.inkSubtle)
            }
            .padding(12)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        collection.isFeaturedTeacher ? palette.gold.opacity(0.45) : palette.rule,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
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

struct CollectionDetailView: View {
    let collectionId: Int64
    @Bindable var model: AppModel
    @State private var detail: CollectionDetail?
    @State private var isLoading = true

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        ScrollView {
            if isLoading {
                ProgressView("Loading collection…")
                    .padding(.vertical, 48)
            } else if let detail {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(detail.name)
                            .font(BaganTheme.displayFont(size: 24))
                            .foregroundStyle(palette.ink)
                            .lineSpacing(3)
                        Text("\(detail.teacherName) · \(DhammaFormatting.formatNumber(detail.talkCount)) talks")
                            .font(.subheadline)
                            .foregroundStyle(palette.inkMuted)
                        if let desc = detail.description {
                            Text(desc)
                                .font(.caption)
                                .foregroundStyle(palette.inkSubtle)
                                .lineSpacing(3)
                        }

                        HStack(spacing: 10) {
                            Button("Play All", systemImage: "play.fill") {
                                model.playCollection(detail.tracks)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.lacquer)

                            Button("Add All to Queue", systemImage: "text.append") {
                                model.enqueueAll(detail.tracks)
                            }
                            .buttonStyle(.bordered)
                            .tint(palette.ink)
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(palette.rule, lineWidth: 1)
                    )

                    LazyVStack(spacing: 8) {
                        ForEach(Array(detail.tracks.enumerated()), id: \.element.id) { index, talk in
                            TalkRowView(talk: talk, model: model, trackNumber: index + 1)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 1200, alignment: .leading)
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
        .task(id: collectionId) {
            isLoading = true
            detail = try? await model.catalogue?.collectionDetail(id: collectionId)
            isLoading = false
        }
    }
}
