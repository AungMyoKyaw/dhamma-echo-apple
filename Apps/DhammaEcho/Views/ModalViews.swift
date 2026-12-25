import AVKit
import DhammaCore
import PDFKit
import SwiftUI

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - Video Player Sheet (AVKit + AirPlay + PiP)

struct VideoPlayerSheetView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                VideoPlayer(player: model.playback.avPlayer)
                    .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle(model.playback.currentTalk?.displayTitle ?? "Video")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    AirPlayRoutePickerView()
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 760, minHeight: 480)
        #endif
    }
}

// MARK: - Native PDFKit Reader Sheet

struct PDFReaderSheetView: View {
    let talk: Talk
    let url: URL
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var document: PDFDocument?
    @State private var currentPageIndex = 0
    @State private var showBookmarks = false
    @State private var isLoading = true
    @State private var loadError: String?

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        NavigationStack {
            Group {
                if let document {
                    PDFKitDocumentView(
                        document: document,
                        initialPageIndex: model.userState.resumes[talk.id]?.pageIndex ?? 0,
                        currentPageIndex: $currentPageIndex,
                        onPageChanged: { index in
                            model.savePDFPage(talkId: talk.id, pageIndex: index)
                        }
                    )
                } else if isLoading {
                    ProgressView("Loading manuscript PDF…")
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
            .navigationTitle(talk.displayTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 12) {
                        Button("Bookmarks", systemImage: "bookmark") {
                            showBookmarks = true
                        }
                        if model.userState.downloads[talk.id] == nil {
                            Button("Download", systemImage: "arrow.down.circle") {
                                model.downloadManager.startDownload(for: talk)
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showBookmarks) {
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
        }
        #if os(macOS)
        .frame(minWidth: 760, minHeight: 620)
        #endif
        .task(id: url) {
            await loadDocument()
        }
    }

    private func loadDocument() async {
        isLoading = true
        loadError = nil
        if url.isFileURL {
            document = PDFDocument(url: url)
            if document == nil { loadError = "Local PDF file could not be decoded." }
            isLoading = false
            return
        }

        var candidates = talk.mediaURLCandidates
        if !candidates.contains(url) {
            candidates.insert(url, at: 0)
        }
        let pdfMagic = Data("%PDF".utf8)
        var lastMessage = "No approved HTTPS PDF URL available."

        for candidate in candidates {
            do {
                let (data, response) = try await URLSession.shared.data(from: candidate)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    lastMessage = "Server returned HTTP \(http.statusCode)."
                    continue
                }
                guard data.prefix(4) == pdfMagic else {
                    lastMessage = "Downloaded data is not a valid PDF document."
                    continue
                }
                if let doc = PDFDocument(data: data) {
                    document = doc
                    isLoading = false
                    return
                }
                lastMessage = "Downloaded PDF could not be decoded."
            } catch {
                lastMessage = error.localizedDescription
            }
        }
        loadError = lastMessage
        isLoading = false
    }
}

// MARK: - Queue Sheet & Quick Jump Modal

struct QueueSheetView: View {
    @Bindable var model: AppModel
    @State private var showClearConfirm = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        NavigationStack {
            Group {
                if model.queueTalks.isEmpty && model.playback.currentTalk == nil {
                    BaganEmptyCard(
                        icon: "list.bullet",
                        title: "Up Next is empty",
                        message: "Add talks from Explore or Collections to queue them."
                    )
                    .padding(20)
                } else {
                    List {
                        if let current = model.playback.currentTalk {
                            Section("Now Playing") {
                                HStack(spacing: 10) {
                                    if let teacherId = current.teacherId {
                                        TeacherAvatarView(
                                            teacherId: teacherId,
                                            teacherName: current.teacherName,
                                            size: 36,
                                            isFeatured: FeaturedTeachers.isFeatured(teacherId)
                                        )
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(current.displayTitle)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(palette.lacquer)
                                            .lineLimit(2)
                                        Text(current.teacherName)
                                            .font(.caption)
                                            .foregroundStyle(palette.inkMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button {
                                        model.playback.togglePlayPause()
                                    } label: {
                                        Image(systemName: model.playback.isPlaying ? "pause.fill" : "play.fill")
                                            .foregroundStyle(palette.lacquer)
                                            .frame(width: 32, height: 32)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Section(model.queueTalks.isEmpty ? "Up Next" : "Up Next (\(model.queueTalks.count))") {
                            if model.queueTalks.isEmpty {
                                Text("No talks queued after the current talk.")
                                    .font(.caption)
                                    .foregroundStyle(palette.inkMuted)
                            } else {
                                ForEach(Array(model.queueTalks.enumerated()), id: \.element.id) { index, talk in
                                    Button {
                                        model.playFromQueue(at: index)
                                    } label: {
                                        HStack(spacing: 10) {
                                            if let teacherId = talk.teacherId {
                                                TeacherAvatarView(
                                                    teacherId: teacherId,
                                                    teacherName: talk.teacherName,
                                                    size: 32,
                                                    isFeatured: FeaturedTeachers.isFeatured(teacherId)
                                                )
                                            }
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(talk.displayTitle)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(palette.ink)
                                                    .lineLimit(2)
                                                Text(talk.teacherName)
                                                    .font(.caption)
                                                    .foregroundStyle(palette.inkMuted)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            FormatBadgeView(talk: talk)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .onDelete { offsets in
                                    model.removeFromQueue(at: offsets)
                                }
                                .onMove { source, destination in
                                    model.moveQueue(from: source, to: destination)
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(palette.paper)
            .navigationTitle("Up Next")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if !model.queueTalks.isEmpty {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Clear", role: .destructive) {
                            showClearConfirm = true
                        }
                    }
                }
            }
            .confirmationDialog("Clear Up Next Queue?", isPresented: $showClearConfirm) {
                Button("Clear Queue", role: .destructive) { model.clearQueue() }
                Button("Cancel", role: .cancel) {}
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #elseif os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }
}

struct QuickJumpView: View {
    @Bindable var model: AppModel
    var onSelectTeacher: (Teacher) -> Void
    var onSelectCollection: (CollectionSummary) -> Void

    @State private var query = ""
    @State private var results: QuickSearchResults = .empty
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var isQueryEmpty: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        NavigationStack {
            List {
                if isQueryEmpty {
                    defaultQuickJumpSections(palette: palette)
                } else if results.teachers.isEmpty && results.collections.isEmpty && results.talks.isEmpty {
                    Text("No teachers, collections, or talks matched \"\(query)\".")
                        .font(.subheadline)
                        .foregroundStyle(palette.inkMuted)
                } else {
                    searchResultsSections(palette: palette)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.paper)
            .navigationTitle("Quick Jump")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $query, prompt: "Jump to a teacher, collection, or talk")
            .onAppear {
                #if DEBUG
                if !model.scenarioQuickJumpQuery.isEmpty { query = model.scenarioQuickJumpQuery }
                #endif
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task(id: query) {
                guard !isQueryEmpty else {
                    results = .empty
                    return
                }
                results = (try? await model.catalogue?.quickSearch(query, perGroup: 6)) ?? .empty
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #elseif os(macOS)
        .frame(minWidth: 540, minHeight: 480)
        #endif
    }

    @ViewBuilder
    private func defaultQuickJumpSections(palette: BaganTheme.Palette) -> some View {
        if !model.recentTalks.isEmpty {
            Section("Recent Listening") {
                ForEach(model.recentTalks.prefix(4)) { talk in
                    Button {
                        dismiss()
                        model.play(talk: talk)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(talk.displayTitle).lineLimit(1)
                                Text(talk.teacherName)
                                    .font(.caption)
                                    .foregroundStyle(palette.inkMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            FormatBadgeView(talk: talk)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        if !model.featuredTeachers.isEmpty {
            Section("Featured Teachers") {
                ForEach(model.featuredTeachers.prefix(6)) { teacher in
                    Button {
                        dismiss()
                        onSelectTeacher(teacher)
                    } label: {
                        HStack(spacing: 10) {
                            TeacherAvatarView(
                                teacherId: teacher.id,
                                teacherName: teacher.name,
                                size: 30,
                                isFeatured: true
                            )
                            Text(teacher.name).lineLimit(1)
                            Spacer()
                            Text("\(DhammaFormatting.formatNumber(teacher.talkCount))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.inkSubtle)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func searchResultsSections(palette: BaganTheme.Palette) -> some View {
        if !results.teachers.isEmpty {
            Section("Teachers") {
                ForEach(results.teachers) { teacher in
                    Button {
                        dismiss()
                        onSelectTeacher(teacher)
                    } label: {
                        HStack(spacing: 10) {
                            TeacherAvatarView(
                                teacherId: teacher.id,
                                teacherName: teacher.name,
                                size: 28,
                                isFeatured: teacher.isFeatured
                            )
                            Text(teacher.name).lineLimit(1)
                            Spacer()
                            Text("\(DhammaFormatting.formatNumber(teacher.talkCount))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.inkSubtle)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        if !results.collections.isEmpty {
            Section("Collections") {
                ForEach(results.collections) { col in
                    Button {
                        dismiss()
                        onSelectCollection(col)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(col.name).lineLimit(2)
                            Text(col.teacherName)
                                .font(.caption)
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        if !results.talks.isEmpty {
            Section("Talks") {
                ForEach(results.talks) { talk in
                    Button {
                        dismiss()
                        model.play(talk: talk)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(talk.displayTitle).lineLimit(1)
                                Text(talk.teacherName)
                                    .font(.caption)
                                    .foregroundStyle(palette.inkMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            FormatBadgeView(talk: talk)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
