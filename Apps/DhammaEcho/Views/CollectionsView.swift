import DhammaCore
import SwiftUI

struct CollectionsView: View {
    @Bindable var model: AppModel
    @State private var searchText = ""
    @State private var collections: [CollectionSummary] = []
    @State private var isLoading = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        ScrollView {
            if isLoading && collections.isEmpty {
                ProgressView("Loading collections…")
                    .padding(.vertical, 48)
            } else if collections.isEmpty {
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
                    ForEach(collections) { collection in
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
                                    Text(collection.teacherName)
                                        .font(.caption)
                                        .foregroundStyle(palette.inkMuted)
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
                                    .strokeBorder(palette.rule, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .frame(maxWidth: 1200)
                .frame(maxWidth: .infinity)
            }
        }
        .background(palette.paper)
        .navigationTitle("Collections")
        .searchable(text: $searchText, prompt: "Filter collections or teachers")
        .task(id: searchText) {
            await loadCollections()
        }
    }

    private func loadCollections() async {
        guard let catalogue = model.catalogue else { return }
        isLoading = true
        collections = (try? await catalogue.collections(
            filter: searchText.isEmpty ? nil : searchText,
            limit: 200,
            offset: 0
        )) ?? []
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
