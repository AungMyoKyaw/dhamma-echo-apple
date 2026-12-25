import AVKit
import DhammaCore
import SwiftUI

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - Video Player Sheet (AVPlayerViewController + PiP + AirPlay)

struct VideoPlayerSheetView: View {
    @Bindable var model: AppModel
    @State private var isPiPActive = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                PiPVideoPlayerView(player: model.playback.avPlayer, isPiPActive: $isPiPActive)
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
        .onDisappear {
            if !isPiPActive && model.playback.currentTalk?.isVideo == true && model.playback.isPlaying {
                model.playback.pause()
            }
        }
        #if os(macOS)
        .frame(minWidth: 760, minHeight: 480)
        #endif
    }
}

#if os(iOS)
private struct PiPVideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    @Binding var isPiPActive: Bool

    func makeCoordinator() -> Coordinator { Coordinator(isPiPActive: $isPiPActive) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }

    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        @Binding var isPiPActive: Bool
        init(isPiPActive: Binding<Bool>) { _isPiPActive = isPiPActive }

        func playerViewControllerDidStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
            isPiPActive = true
        }

        func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
            isPiPActive = false
        }
    }
}
#elseif os(macOS)
private struct PiPVideoPlayerView: NSViewRepresentable {
    let player: AVPlayer
    @Binding var isPiPActive: Bool

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.allowsPictureInPicturePlayback = true
        view.controlsStyle = .floating
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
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
                                            .frame(minWidth: 44, minHeight: 44)
                                            .contentShape(Rectangle())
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
    @FocusState private var isSearchFocused: Bool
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
            .searchFocused($isSearchFocused)
            .onAppear {
                isSearchFocused = true
                #if DEBUG
                if !model.scenarioQuickJumpQuery.isEmpty { query = model.scenarioQuickJumpQuery }
                #endif
            }
            .onSubmit(of: .search) {
                if let firstTalk = results.talks.first {
                    dismiss()
                    model.play(talk: firstTalk)
                } else if let firstTeacher = results.teachers.first {
                    dismiss()
                    onSelectTeacher(firstTeacher)
                } else if let firstCollection = results.collections.first {
                    dismiss()
                    onSelectCollection(firstCollection)
                }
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
                let playableOnly = !model.userState.settings.includeArchivalFormats
                results = (try? await model.catalogue?.quickSearch(query, playableOnly: playableOnly, perGroup: 6)) ?? .empty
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
                                Text(talk.displayTitle).lineLimit(1).myanmarScriptSafeLine()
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
                            Text(teacher.name).lineLimit(1).myanmarScriptSafeLine()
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
                            Text(teacher.name).lineLimit(1).myanmarScriptSafeLine()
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
                            Text(col.name).lineLimit(2).myanmarScriptSafeLine()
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
                                Text(talk.displayTitle).lineLimit(1).myanmarScriptSafeLine()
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
