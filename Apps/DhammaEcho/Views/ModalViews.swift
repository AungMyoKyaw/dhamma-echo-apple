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
    @State private var isLoading = true
    @State private var loadError: String?

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        NavigationStack {
            Group {
                if let document {
                    PDFKitDocumentView(document: document)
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
                    if model.userState.downloads[talk.id] == nil {
                        Button("Download", systemImage: "arrow.down.circle") {
                            model.downloadManager.startDownload(for: talk)
                        }
                    }
                }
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
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let doc = PDFDocument(data: data) {
                document = doc
            } else {
                loadError = "Downloaded data is not a valid PDF document."
            }
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}

#if os(macOS)
private struct PDFKitDocumentView: NSViewRepresentable {
    let document: PDFDocument

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = document
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document !== document {
            nsView.document = document
        }
    }
}
#elseif os(iOS)
private struct PDFKitDocumentView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = document
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document !== document {
            uiView.document = document
        }
    }
}
#endif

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
                if model.queueTalks.isEmpty {
                    BaganEmptyCard(
                        icon: "list.bullet",
                        title: "Up Next is empty",
                        message: "Add talks from Explore or Collections to queue them."
                    )
                    .padding(20)
                } else {
                    List {
                        ForEach(model.queueTalks) { talk in
                            Button {
                                model.play(talk: talk)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(talk.displayTitle)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(palette.ink)
                                    Text(talk.teacherName)
                                        .font(.caption)
                                        .foregroundStyle(palette.inkMuted)
                                }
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
                    .scrollContentBackground(.hidden)
                }
            }
            .background(palette.paper)
            .navigationTitle("Up Next (\(model.queueTalks.count))")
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
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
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

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        NavigationStack {
            List {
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
                                    Text(teacher.name)
                                    Spacer()
                                    Text("\(teacher.talkCount)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(palette.inkSubtle)
                                }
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
                                    Text(col.name)
                                    Text(col.teacherName)
                                        .font(.caption)
                                        .foregroundStyle(palette.inkMuted)
                                }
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
                                    }
                                    Spacer()
                                    FormatBadgeView(talk: talk)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Quick Jump")
            .searchable(text: $query, prompt: "Jump to a teacher, collection, or talk")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task(id: query) {
                results = (try? await model.catalogue?.quickSearch(query, perGroup: 6)) ?? .empty
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 460)
        #endif
    }
}
