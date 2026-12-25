import DhammaCore
import PDFKit
import SwiftUI

enum PDFAppearanceMode: String, CaseIterable, Identifiable {
    case original = "Original"
    case sepia = "Sepia"
    case lacquerDark = "Dark"

    var id: String { rawValue }
}

private struct PDFOutlineRow: Identifiable {
    let id = UUID()
    let title: String
    let pageIndex: Int
    let depth: Int
}

struct PDFReaderSheetView: View {
    let talk: Talk
    let url: URL
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var document: PDFDocument?
    @State private var resolvedFileURL: URL?
    @State private var currentPageIndex = 0
    @State private var pageCount = 0
    @State private var appearance: PDFAppearanceMode = .original
    @State private var showBookmarks = false
    @State private var showOutline = false
    @State private var showSearch = false
    @State private var searchQuery = ""
    @State private var searchMatches: [PDFSelection] = []
    @State private var activeMatchIndex = 0
    @State private var isLoading = true
    @State private var loadProgress: Double = 0
    @State private var loadProgressText = ""
    @State private var loadError: String?

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        NavigationStack {
            ZStack(alignment: .bottom) {
                readerBody(palette: palette)
                if pageCount > 1, document != nil {
                    pageScrubberPill(palette: palette)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 14)
                }
            }
            .navigationTitle(talk.displayTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    readerToolbarActions
                }
            }
            .sheet(isPresented: $showBookmarks) { bookmarksSheet(palette: palette) }
            .sheet(isPresented: $showOutline) { outlineSheet(palette: palette) }
        }
        #if os(macOS)
        .frame(minWidth: 780, minHeight: 640)
        #endif
        .task(id: url) {
            await loadDocument()
        }
    }

    @ViewBuilder
    private func readerBody(palette: BaganTheme.Palette) -> some View {
        if let document {
            VStack(spacing: 0) {
                if showSearch {
                    inDocumentSearchBar(palette: palette)
                    Divider().overlay(palette.rule)
                }
                PDFKitDocumentView(
                    document: document,
                    initialPageIndex: model.userState.resumes[talk.id]?.pageIndex ?? 0,
                    currentPageIndex: $currentPageIndex,
                    onPageChanged: { index in
                        model.savePDFPage(talkId: talk.id, pageIndex: index)
                    }
                )
                .modifier(PDFAppearanceFilterModifier(mode: appearance))
            }
        } else if isLoading {
            VStack(spacing: 12) {
                if loadProgress > 0 {
                    ProgressView(value: loadProgress)
                        .frame(maxWidth: 260)
                        .tint(palette.lacquer)
                    Text(loadProgressText.isEmpty ? "\(Int(loadProgress * 100))%" : loadProgressText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.inkMuted)
                } else {
                    ProgressView("Loading manuscript PDF…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.paper)
        } else {
            BaganEmptyCard(
                icon: "doc.text.magnifyingglass",
                title: "Could not open PDF",
                message: loadError ?? "The remote PDF could not be loaded.",
                actionTitle: "Retry"
            ) {
                Task { await loadDocument() }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.paper)
        }
    }

    private var readerToolbarActions: some View {
        HStack(spacing: 10) {
            if document != nil {
                Button("Search", systemImage: "magnifyingglass") {
                    showSearch.toggle()
                }
                if !outlineRows.isEmpty {
                    Button("Chapters", systemImage: "list.bullet.indent") {
                        showOutline = true
                    }
                }
                Menu {
                    Picker("Page Appearance", selection: $appearance) {
                        ForEach(PDFAppearanceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                } label: {
                    Image(systemName: "sun.min")
                }
                .accessibilityLabel("Page appearance")
            }

            Button("Bookmarks", systemImage: "bookmark") {
                showBookmarks = true
            }

            if let shareTarget = resolvedFileURL ?? talk.validatedHTTPSURL {
                ShareLink(item: shareTarget, subject: Text(talk.displayTitle), message: Text(talk.teacherName)) {
                    Image(systemName: "square.and.arrow.up")
                }
            }

            if model.userState.downloads[talk.id] == nil {
                Button("Download", systemImage: "arrow.down.circle") {
                    model.downloadManager.startDownload(for: talk)
                }
            }
        }
    }

    private func inDocumentSearchBar(palette: BaganTheme.Palette) -> some View {
        HStack(spacing: 8) {
            TextField("Find in PDF…", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
                .font(.subheadline)
                .onSubmit { runSearch() }
            Button("Find") { runSearch() }
                .buttonStyle(BaganSecondaryButtonStyle(compact: true))
            if !searchMatches.isEmpty {
                Text("\(activeMatchIndex + 1)/\(searchMatches.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.inkMuted)
                Button { stepMatch(delta: -1) } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.plain)
                Button { stepMatch(delta: 1) } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(palette.surfaceSoft)
    }

    private func pageScrubberPill(palette: BaganTheme.Palette) -> some View {
        HStack(spacing: 12) {
            Text("Page \(currentPageIndex + 1) of \(pageCount)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(palette.ink)
                .fixedSize()
            Slider(
                value: Binding(
                    get: { Double(currentPageIndex) },
                    set: { newVal in
                        let idx = max(0, min(Int(newVal.rounded()), pageCount - 1))
                        currentPageIndex = idx
                        model.savePDFPage(talkId: talk.id, pageIndex: idx)
                    }
                ),
                in: 0...Double(max(pageCount - 1, 1))
            )
            .tint(palette.lacquer)
            .frame(maxWidth: 200)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.rule, lineWidth: 1))
    }

    private func bookmarksSheet(palette: BaganTheme.Palette) -> some View {
        NavigationStack {
            ScrollView {
                StudyBookmarksSection(
                    talkId: talk.id,
                    currentPosition: 0,
                    currentPageIndex: currentPageIndex,
                    model: model
                ) { bookmark in
                    if let page = bookmark.pageIndex {
                        currentPageIndex = page
                        model.savePDFPage(talkId: talk.id, pageIndex: page)
                    }
                    showBookmarks = false
                }
                .padding(20)
            }
            .background(palette.paper)
            .navigationTitle("Bookmarks")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showBookmarks = false }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 340)
        #endif
    }

    private func outlineSheet(palette: BaganTheme.Palette) -> some View {
        NavigationStack {
            List(outlineRows) { row in
                Button {
                    currentPageIndex = row.pageIndex
                    model.savePDFPage(talkId: talk.id, pageIndex: row.pageIndex)
                    showOutline = false
                } label: {
                    HStack {
                        Text(row.title)
                            .padding(.leading, CGFloat(row.depth * 14))
                        Spacer()
                        Text("p.\(row.pageIndex + 1)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.inkSubtle)
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("Chapters")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showOutline = false }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    private var outlineRows: [PDFOutlineRow] {
        guard let doc = document, let root = doc.outlineRoot else { return [] }
        var rows: [PDFOutlineRow] = []
        func walk(_ node: PDFOutline, depth: Int) {
            for idx in 0..<node.numberOfChildren {
                guard let child = node.child(at: idx) else { continue }
                let pageIdx = child.destination?.page.map { doc.index(for: $0) } ?? NSNotFound
                if pageIdx != NSNotFound, let label = child.label, !label.isEmpty {
                    rows.append(PDFOutlineRow(title: label, pageIndex: pageIdx, depth: depth))
                }
                walk(child, depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        return rows
    }

    private func runSearch() {
        guard let doc = document else { return }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchMatches = []
            return
        }
        let matches = doc.findString(trimmed, withOptions: [.caseInsensitive])
        searchMatches = matches
        activeMatchIndex = 0
        jumpToCurrentMatch()
    }

    private func stepMatch(delta: Int) {
        guard !searchMatches.isEmpty else { return }
        activeMatchIndex = (activeMatchIndex + delta + searchMatches.count) % searchMatches.count
        jumpToCurrentMatch()
    }

    private func jumpToCurrentMatch() {
        guard let doc = document, searchMatches.indices.contains(activeMatchIndex),
              let page = searchMatches[activeMatchIndex].pages.first else { return }
        let idx = doc.index(for: page)
        if idx != NSNotFound {
            currentPageIndex = idx
        }
    }

    private func loadDocument() async {
        isLoading = true
        loadError = nil
        loadProgress = 0
        loadProgressText = ""

        if url.isFileURL {
            resolvedFileURL = url
            let doc = PDFDocument(url: url)
            document = doc
            pageCount = doc?.pageCount ?? 0
            if doc == nil { loadError = "Local PDF file could not be decoded." }
            isLoading = false
            return
        }

        var candidates = talk.mediaURLCandidates
        if !candidates.contains(url) {
            candidates.insert(url, at: 0)
        }

        do {
            let localCached = try await ManuscriptCache.shared.fetchPDF(
                talkId: talk.id,
                candidates: candidates
            ) { fraction, received, total in
                Task { @MainActor in
                    loadProgress = fraction
                    if total > 0 {
                        loadProgressText = "\(DhammaFormatting.formatBytes(received)) / \(DhammaFormatting.formatBytes(total))"
                    } else if received > 0 {
                        loadProgressText = DhammaFormatting.formatBytes(received)
                    }
                }
            }
            resolvedFileURL = localCached
            let doc = PDFDocument(url: localCached)
            document = doc
            pageCount = doc?.pageCount ?? 0
            if doc == nil {
                loadError = "Downloaded PDF could not be decoded."
            }
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}

private struct PDFAppearanceFilterModifier: ViewModifier {
    let mode: PDFAppearanceMode

    func body(content: Content) -> some View {
        switch mode {
        case .original:
            content
        case .sepia:
            content
                .colorMultiply(Color(red: 0.96, green: 0.91, blue: 0.80))
        case .lacquerDark:
            content
                .colorInvert()
                .contrast(0.88)
        }
    }
}
