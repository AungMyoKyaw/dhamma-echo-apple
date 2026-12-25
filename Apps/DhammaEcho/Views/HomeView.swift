import DhammaCore
import SwiftUI

struct HomeView: View {
    @Bindable var model: AppModel
    var onSelectTeacher: (Teacher) -> Void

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

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: isCompactWidth ? 22 : 18) {
                headerAndCatalogueBar(palette: palette)

                if let resumeTalk = model.playback.currentTalk ?? model.recentTalks.first {
                    continueListeningCard(talk: resumeTalk, palette: palette)
                }

                if !model.featuredTeachers.isEmpty {
                    featuredTeachersSection(palette: palette)
                }

                recentListeningSection(palette: palette)

                if !model.favoriteTalks.isEmpty {
                    favoritesPreviewSection(palette: palette)
                }

                silentSittingCard(palette: palette)
            }
            .padding(.horizontal, isCompactWidth ? 16 : 24)
            .padding(.top, isCompactWidth ? 8 : 14)
            .padding(.bottom, isCompactWidth ? 36 : 24)
            .frame(maxWidth: 1160, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(palette.paper)
        .navigationTitle(isCompactWidth ? "Dhamma Echo" : "Home")
        #if os(iOS)
        .navigationBarTitleDisplayMode(isCompactWidth ? .large : .inline)
        #endif
    }

    // MARK: - Editorial Header & Interactive Catalogue Bar

    private func headerAndCatalogueBar(palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isCompactWidth {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Listening Room")
                            .font(BaganTheme.displayFont(size: 26))
                            .foregroundStyle(palette.ink)
                        Text("Myanmar Dhamma audio, video, and manuscripts — quiet, offline-ready, and yours.")
                            .font(.subheadline)
                            .foregroundStyle(palette.inkMuted)
                    }
                    Spacer()
                }
            } else {
                Text("Quiet Myanmar Dhamma audio, video, and manuscripts.")
                    .font(.subheadline)
                    .foregroundStyle(palette.inkMuted)
            }

            catalogueQuickBar(palette: palette)
        }
    }

    private struct CatalogueTile: Identifiable {
        let id: String
        let label: LocalizedStringKey
        let count: String
        let icon: String
        let accent: Color
        let tintSoft: Color
        let action: () -> Void
    }

    private func catalogueQuickBar(palette: BaganTheme.Palette) -> some View {
        let includeArchival = model.userState.settings.includeArchivalFormats
        let audioTotal = includeArchival ? model.summary.audioCount : model.summary.playableAudioCount
        let videoTotal = includeArchival ? model.summary.videoCount : model.summary.playableVideoCount
        let ebookTotal = includeArchival ? model.summary.ebookCount : model.summary.playableEbookCount
        let teacherTotal = includeArchival ? model.summary.teacherCount : model.summary.playableTeacherCount
        let tiles: [CatalogueTile] = [
            CatalogueTile(
                id: "audio",
                label: "Audio Talks",
                count: DhammaFormatting.formatNumber(audioTotal),
                icon: "waveform",
                accent: palette.gold,
                tintSoft: palette.goldSoft,
                action: { model.openExplore(kind: .audio) }
            ),
            CatalogueTile(
                id: "video",
                label: "Videos",
                count: DhammaFormatting.formatNumber(videoTotal),
                icon: "play.rectangle",
                accent: palette.lacquer,
                tintSoft: palette.lacquerSoft,
                action: { model.openExplore(kind: .video) }
            ),
            CatalogueTile(
                id: "ebooks",
                label: "eBooks",
                count: DhammaFormatting.formatNumber(ebookTotal),
                icon: "book.closed",
                accent: palette.sage,
                tintSoft: palette.sageSoft,
                action: { model.openExplore(kind: .ebook) }
            ),
            CatalogueTile(
                id: "teachers",
                label: "Teachers",
                count: DhammaFormatting.formatNumber(teacherTotal),
                icon: "person.2",
                accent: palette.ink,
                tintSoft: palette.surfaceSoft,
                action: { model.selectedRoute = .teachers }
            ),
        ]

        let columns = isCompactWidth
            ? [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            : [
                GridItem(.flexible(), spacing: 10),
                GridItem(.flexible(), spacing: 10),
                GridItem(.flexible(), spacing: 10),
                GridItem(.flexible(), spacing: 10),
            ]

        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(tiles) { tile in
                CatalogueStatButton(tile: tile)
            }
        }
    }

    // MARK: - Continue Listening Hero

    private func continueListeningCard(talk: Talk, palette: BaganTheme.Palette) -> some View {
        let isCurrent = model.playback.currentTalk?.id == talk.id
        let isPlayingThis = isCurrent && model.playback.isPlaying
        let savedResume = model.userState.resumes[talk.id]

        let elapsed: Double = isCurrent ? model.playback.currentTime : (savedResume?.position ?? 0)
        let total: Double = {
            if isCurrent && model.playback.duration > 0 {
                return model.playback.duration
            }
            return savedResume?.duration ?? 0
        }()
        let progress = total > 0 ? min(max(elapsed / total, 0), 1) : 0
        let remaining = max(0, total - elapsed)

        return VStack(alignment: .leading, spacing: 14) {
            continueListeningStatusRow(
                talk: talk,
                isPlayingThis: isPlayingThis,
                remaining: remaining,
                total: total,
                palette: palette
            )
            continueListeningBodyRow(talk: talk, isPlayingThis: isPlayingThis, palette: palette)
            if total > 0 {
                VStack(spacing: 5) {
                    BaganProgressTrack(progress: progress, height: 4)
                    HStack {
                        Text(DhammaFormatting.formatDuration(elapsed))
                        Spacer()
                        Text(DhammaFormatting.formatDuration(total))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(palette.inkSubtle)
                }
            }
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isPlayingThis ? palette.lacquer.opacity(0.4) : palette.rule, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture {
            #if os(iOS)
            if isCurrent {
                if talk.isVideo {
                    model.isVideoPresented = true
                } else {
                    model.isNowPlayingPresented = true
                }
            } else {
                model.play(talk: talk)
            }
            #else
            model.toggleOrPlay(talk: talk)
            #endif
        }
    }

    private func continueListeningStatusRow(
        talk: Talk,
        isPlayingThis: Bool,
        remaining: Double,
        total: Double,
        palette: BaganTheme.Palette
    ) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isPlayingThis ? palette.lacquer : palette.gold)
                    .frame(width: 7, height: 7)
                Text(isPlayingThis ? "Now Playing" : "Continue Listening")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isPlayingThis ? palette.lacquer : palette.inkMuted)
            }
            if remaining > 5 && total > 0 {
                Text("·").foregroundStyle(palette.inkSubtle)
                Text("\(DhammaFormatting.formatDuration(remaining)) left")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.inkMuted)
            }
            Spacer()
            FormatBadgeView(talk: talk)
        }
    }

    private func continueListeningBodyRow(
        talk: Talk,
        isPlayingThis: Bool,
        palette: BaganTheme.Palette
    ) -> some View {
        let isFav = model.isFavorite(talk.id)
        return HStack(alignment: .center, spacing: 14) {
            if let teacherId = talk.teacherId {
                TeacherAvatarView(
                    teacherId: teacherId,
                    teacherName: talk.teacherName,
                    size: isCompactWidth ? 48 : 56,
                    isFeatured: FeaturedTeachers.isFeatured(teacherId)
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(talk.displayTitle)
                    .font((isCompactWidth ? Font.subheadline : Font.callout).weight(.semibold))
                    .foregroundStyle(palette.ink)
                    .lineSpacing(4)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(talk.teacherName)
                    .font(.subheadline)
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if !isCompactWidth {
                    Button {
                        model.toggleFavorite(talkId: talk.id)
                    } label: {
                        Image(systemName: isFav ? "heart.fill" : "heart")
                            .font(.subheadline)
                            .foregroundStyle(isFav ? palette.lacquer : palette.inkMuted)
                            .frame(width: 36, height: 36)
                            .background(palette.surfaceSoft, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(isFav ? "Remove from Favorites" : "Save to Favorites")
                }

                Button {
                    model.toggleOrPlay(talk: talk)
                } label: {
                    Label(isPlayingThis ? "Pause" : "Resume", systemImage: isPlayingThis ? "pause.fill" : "play.fill")
                }
                .buttonStyle(BaganPrimaryButtonStyle(compact: isCompactWidth))
            }
        }
    }

    // MARK: - Featured Teachers

    private func featuredTeachersSection(palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BaganSectionHeading(
                title: "Featured Teachers",
                subtitle: "Trusted voices in the catalogue",
                actionTitle: "See All"
            ) {
                model.selectedRoute = .teachers
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(model.featuredTeachers) { teacher in
                        FeaturedTeacherCard(
                            teacher: teacher,
                            cardWidth: isCompactWidth ? 162 : 172,
                            onSelect: { onSelectTeacher(teacher) }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Recent Listening

    private func recentListeningSection(palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BaganSectionHeading(
                title: "Recent Listening",
                subtitle: "Synced privately across your Apple devices",
                actionTitle: model.recentTalks.count > 6 ? "View All" : nil
            ) {
                model.openLibrary(segment: .history)
            }

            if model.recentTalks.isEmpty {
                BaganEmptyCard(
                    icon: "waveform",
                    title: "Your listening room is quiet",
                    message: "Explore over 47,000 audio talks, videos, and manuscripts to start listening.",
                    actionTitle: "Browse Explore"
                ) {
                    model.openExplore(kind: .all)
                }
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(model.recentTalks.prefix(6)) { talk in
                        TalkRowView(talk: talk, model: model)
                    }
                }
            }
        }
    }

    // MARK: - Favorites Preview

    private func favoritesPreviewSection(palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BaganSectionHeading(
                title: "Favorites",
                subtitle: "\(model.favoriteTalks.count) saved talks",
                actionTitle: "View All"
            ) {
                model.openLibrary(segment: .favorites)
            }

            LazyVStack(spacing: 8) {
                ForEach(model.favoriteTalks.prefix(4)) { talk in
                    TalkRowView(talk: talk, model: model)
                }
            }
        }
    }

    private func silentSittingCard(palette: BaganTheme.Palette) -> some View {
        Button {
            model.isMeditationPresented = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "bell.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.gold)
                    .frame(width: 38, height: 38)
                    .background(palette.goldSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Silent Sitting Timer")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.ink)
                    Text("Zero-network meditation timer with Burmese kyizi temple bell.")
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(palette.inkSubtle)
            }
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.rule, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Subviews

    private struct CatalogueStatButton: View {
        let tile: CatalogueTile
        @State private var isHovered = false
        @Environment(\.colorScheme) private var colorScheme

        var body: some View {
            let palette = BaganTheme.palette(for: colorScheme)
            Button(action: tile.action) {
                HStack(spacing: 10) {
                    Image(systemName: tile.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tile.accent)
                        .frame(width: 30, height: 30)
                        .background(tile.tintSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(tile.count)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                        Text(tile.label)
                            .font(.caption2)
                            .foregroundStyle(palette.inkMuted)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isHovered ? tile.accent : palette.inkSubtle.opacity(0.65))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    isHovered ? palette.surfaceSoft : palette.surface,
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(isHovered ? tile.accent.opacity(0.45) : palette.rule, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            #if os(macOS)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
            #endif
        }
    }
}

private struct FeaturedTeacherCard: View {
    let teacher: Teacher
    let cardWidth: CGFloat
    let onSelect: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        Button(action: onSelect) {
            VStack(spacing: 8) {
                TeacherAvatarView(
                    teacherId: teacher.id,
                    teacherName: teacher.name,
                    size: 56,
                    isFeatured: true
                )

                Text(teacher.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.ink)
                    .lineSpacing(3)
                    .lineLimit(2)
                    .minimumScaleFactor(0.88)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .top)

                Text("\(DhammaFormatting.formatNumber(teacher.talkCount)) talks")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(palette.inkSubtle)
            }
            .frame(width: cardWidth)
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .background(
                isHovered ? palette.surfaceSoft : palette.surface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isHovered ? palette.gold.opacity(0.65) : palette.rule,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        #endif
    }
}
