import DhammaCore
import SwiftUI

struct ExploreView: View {
    @Bindable var model: AppModel
    @State private var searchText = ""
    @State private var selectedKind: MediaKind = .all
    @State private var selectedLanguage: String?
    @State private var selectedCategoryId: Int64?
    @State private var playableOnly = true
    @State private var didInitializePlayableDefault = false
    @State private var page: SearchPage = .empty
    @State private var isLoading = false
    @State private var errorMessage: String?

    @Environment(\.colorScheme) private var colorScheme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private var isCompactWidth: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    private var hasActiveFilters: Bool {
        selectedKind != .all || selectedLanguage != nil || selectedCategoryId != nil || playableOnly || !searchText.isEmpty
    }

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(spacing: 0) {
            filterBar(palette: palette)
                .padding(.horizontal, isCompactWidth ? 16 : 20)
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
                        resultsSummaryHeader(palette: palette)

                        ForEach(page.items) { talk in
                            TalkRowView(talk: talk, model: model)
                                .onAppear {
                                    if talk.id == page.items.last?.id,
                                       page.items.count < page.total,
                                       !isLoading {
                                        Task { await loadPage(reset: false) }
                                    }
                                }
                        }

                        if page.items.count < page.total {
                            Button {
                                Task { await loadPage(reset: false) }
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
                }
                .padding(.horizontal, isCompactWidth ? 16 : 20)
                .padding(.vertical, 14)
                .frame(maxWidth: 1160)
                .frame(maxWidth: .infinity)
            }
            .background(palette.paper)
        }
        .navigationTitle("Explore")
        .searchable(text: $searchText, prompt: "Search talks, Myanmar titles, or teachers")
        .onAppear {
            if !didInitializePlayableDefault {
                playableOnly = !model.userState.settings.includeArchivalFormats
                didInitializePlayableDefault = true
            }
            consumePendingKind()
            #if DEBUG
            if !model.scenarioExploreSearch.isEmpty { searchText = model.scenarioExploreSearch }
            if let lang = model.scenarioExploreLanguage { selectedLanguage = lang }
            if model.scenarioExplorePlayableOnly { playableOnly = true }
            #endif
        }
        .onChange(of: model.pendingExploreKind) { _, _ in consumePendingKind() }
        .task(id: querySignature) {
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            await loadPage(reset: true)
        }
    }

    private func consumePendingKind() {
        if let pending = model.pendingExploreKind {
            selectedKind = pending
            model.pendingExploreKind = nil
        }
    }

    private var querySignature: String {
        "\(searchText)|\(selectedKind.rawValue)|\(selectedLanguage ?? "")|\(selectedCategoryId ?? -1)|\(playableOnly)"
    }

    private func resultsSummaryHeader(palette: BaganTheme.Palette) -> some View {
        HStack {
            Text("\(DhammaFormatting.formatNumber(page.total)) results")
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
    }

    @ViewBuilder
    private func filterBar(palette: BaganTheme.Palette) -> some View {
        if isCompactWidth {
            VStack(spacing: 8) {
                Picker("Format", selection: $selectedKind) {
                    ForEach(MediaKind.allCases) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                ScrollView(.horizontal, showsIndicators: false) {
                    secondaryFilterChips(palette: palette)
                }
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Picker("Format", selection: $selectedKind) {
                        ForEach(MediaKind.allCases) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 290)

                    secondaryFilterChips(palette: palette)
                }
                .frame(maxWidth: 1160, alignment: .leading)
            }
        }
    }

    private func secondaryFilterChips(palette: BaganTheme.Palette) -> some View {
        HStack(spacing: 8) {
            Menu {
                Button("All Languages") { selectedLanguage = nil }
                Button("Myanmar") { selectedLanguage = "myanmar" }
                Button("English") { selectedLanguage = "english" }
            } label: {
                filterChipLabel(
                    title: languageLabel,
                    systemImage: "globe",
                    isActive: selectedLanguage != nil,
                    palette: palette
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if !model.categories.isEmpty {
                Menu {
                    Button("All Categories") { selectedCategoryId = nil }
                    ForEach(model.categories) { cat in
                        Button("\(cat.name) (\(DhammaFormatting.formatNumber(cat.count)))") {
                            selectedCategoryId = cat.id
                        }
                    }
                } label: {
                    filterChipLabel(
                        title: categoryLabel,
                        systemImage: "line.3.horizontal.decrease.circle",
                        isActive: selectedCategoryId != nil,
                        palette: palette
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Button {
                playableOnly.toggle()
            } label: {
                BaganFilterPill(
                    title: "Playable Only",
                    systemImage: playableOnly ? "checkmark.circle.fill" : "play.circle",
                    isActive: playableOnly,
                    activeFill: palette.sageSoft,
                    activeForeground: palette.sage
                )
            }
            .buttonStyle(.plain)

            if hasActiveFilters {
                Button("Reset") { resetFilters() }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.lacquer)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 6)
            }
        }
    }

    private func filterChipLabel(
        title: String,
        systemImage: String,
        isActive: Bool,
        activeTint: Color? = nil,
        activeSoft: Color? = nil,
        palette: BaganTheme.Palette
    ) -> some View {
        let fg = isActive ? (activeTint ?? palette.lacquer) : palette.inkMuted
        let bg = isActive ? (activeSoft ?? palette.lacquerSoft) : palette.surface
        return HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.caption2.weight(.semibold))
            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundStyle(fg)
        .background(bg, in: Capsule())
        .overlay(
            Capsule().strokeBorder(isActive ? fg.opacity(0.4) : palette.rule, lineWidth: 1)
        )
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
        playableOnly = !model.userState.settings.includeArchivalFormats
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
