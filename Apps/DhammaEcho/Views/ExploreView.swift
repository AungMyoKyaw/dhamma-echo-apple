import DhammaCore
import SwiftUI

struct ExploreView: View {
    @Bindable var model: AppModel
    @State private var searchText = ""
    @State private var selectedKind: MediaKind = .all
    @State private var selectedLanguage: String?
    @State private var selectedCategoryId: Int64?
    @State private var playableOnly = false
    @State private var page: SearchPage = .empty
    @State private var isLoading = false
    @State private var errorMessage: String?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(spacing: 0) {
            filterBar(palette: palette)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(palette.paper)

            Divider().overlay(palette.rule)

            ScrollView {
                LazyVStack(spacing: 8) {
                    if let errorMessage {
                        BaganEmptyCard(
                            icon: "exclamationmark.triangle",
                            title: "Catalogue query failed",
                            message: errorMessage,
                            actionTitle: "Retry"
                        ) {
                            Task { await loadPage(reset: true) }
                        }
                    } else if isLoading && page.items.isEmpty {
                        ProgressView("Searching catalogue…")
                            .padding(.vertical, 48)
                    } else if page.items.isEmpty {
                        BaganEmptyCard(
                            icon: "magnifyingglass",
                            title: "No talks matched",
                            message: searchText.isEmpty
                                ? "Try widening your format or language filters."
                                : "No catalogue items matched \"\(searchText)\".",
                            actionTitle: "Clear Filters"
                        ) {
                            resetFilters()
                        }
                    } else {
                        HStack {
                            Text("\(DhammaFormatting.formatNumber(page.total)) results")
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

                        ForEach(page.items) { talk in
                            TalkRowView(talk: talk, model: model)
                        }

                        if page.items.count < page.total {
                            Button {
                                Task { await loadPage(reset: false) }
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
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: 1200)
                .frame(maxWidth: .infinity)
            }
            .background(palette.paper)
        }
        .navigationTitle("Explore")
        .searchable(text: $searchText, prompt: "Search talks, Myanmar titles, or teachers")
        .task(id: querySignature) {
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            await loadPage(reset: true)
        }
    }

    private var querySignature: String {
        "\(searchText)|\(selectedKind.rawValue)|\(selectedLanguage ?? "")|\(selectedCategoryId ?? -1)|\(playableOnly)"
    }

    private func filterBar(palette: BaganTheme.Palette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Picker("Format", selection: $selectedKind) {
                    ForEach(MediaKind.allCases) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)

                Menu {
                    Button("All Languages") { selectedLanguage = nil }
                    Button("Myanmar") { selectedLanguage = "myanmar" }
                    Button("English") { selectedLanguage = "english" }
                } label: {
                    Label(languageLabel, systemImage: "globe")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(selectedLanguage != nil ? palette.lacquer : palette.inkMuted)

                if !model.categories.isEmpty {
                    Menu {
                        Button("All Categories") { selectedCategoryId = nil }
                        ForEach(model.categories) { cat in
                            Button("\(cat.name) (\(DhammaFormatting.formatNumber(cat.count)))") {
                                selectedCategoryId = cat.id
                            }
                        }
                    } label: {
                        Label(categoryLabel, systemImage: "line.3.horizontal.decrease.circle")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .tint(selectedCategoryId != nil ? palette.lacquer : palette.inkMuted)
                }

                Toggle("Playable Only", isOn: $playableOnly)
                    .toggleStyle(.button)
                    .font(.caption.weight(.medium))
                    .tint(palette.sage)
            }
        }
    }

    private var languageLabel: String {
        switch selectedLanguage {
        case "myanmar": "Myanmar"
        case "english": "English"
        default: "Language"
        }
    }

    private var categoryLabel: String {
        if let id = selectedCategoryId,
           let cat = model.categories.first(where: { $0.id == id }) {
            return cat.name
        }
        return "Category"
    }

    private func resetFilters() {
        searchText = ""
        selectedKind = .all
        selectedLanguage = nil
        selectedCategoryId = nil
        playableOnly = false
    }

    private func loadPage(reset: Bool) async {
        guard let catalogue = model.catalogue else { return }
        isLoading = true
        errorMessage = nil
        let limit = model.userState.settings.browseLimit
        let offset = reset ? 0 : page.items.count
        let query = SearchQuery(
            text: searchText,
            kind: selectedKind,
            language: selectedLanguage,
            categoryId: selectedCategoryId,
            playableOnly: playableOnly,
            limit: limit,
            offset: offset
        )
        do {
            let next = try await catalogue.searchMedia(query)
            if reset {
                page = next
            } else {
                page = SearchPage(items: page.items + next.items, total: next.total)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
