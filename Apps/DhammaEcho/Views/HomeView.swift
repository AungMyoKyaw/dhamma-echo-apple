import DhammaCore
import SwiftUI

struct HomeView: View {
    @Bindable var model: AppModel
    var onSelectTeacher: (Teacher) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerSection(palette: palette)

                if let resumeTalk = model.playback.currentTalk ?? model.recentTalks.first {
                    resumeHeroCard(talk: resumeTalk, palette: palette)
                }

                statsStrip(palette: palette)

                if !model.featuredTeachers.isEmpty {
                    featuredTeachersSection(palette: palette)
                }

                recentListeningSection(palette: palette)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 20)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(palette.paper)
        .navigationTitle("Dhamma Echo")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
    }

    private func headerSection(palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Dhamma, without the noise.")
                .font(BaganTheme.displayFont(size: 28))
                .foregroundStyle(palette.ink)
            Text("A quiet listening room for Myanmar Dhamma audio, video, and manuscripts.")
                .font(.subheadline)
                .foregroundStyle(palette.inkMuted)
        }
    }

    private func resumeHeroCard(talk: Talk, palette: BaganTheme.Palette) -> some View {
        let resume = model.userState.resumes[talk.id]
        let isPlayingThis = model.playback.currentTalk?.id == talk.id && model.playback.isPlaying

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Continue Listening", systemImage: "headphones")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.lacquer)
                Spacer()
                FormatBadgeView(talk: talk)
            }

            HStack(spacing: 14) {
                if let teacherId = talk.teacherId {
                    TeacherAvatarView(
                        teacherId: teacherId,
                        teacherName: talk.teacherName,
                        size: 52,
                        isFeatured: FeaturedTeachers.isFeatured(teacherId)
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(talk.displayTitle)
                        .font(.headline)
                        .foregroundStyle(palette.ink)
                        .lineSpacing(3)
                        .lineLimit(2)
                    Text(talk.teacherName)
                        .font(.subheadline)
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: 8)

                Button {
                    if model.playback.currentTalk?.id == talk.id {
                        model.playback.togglePlayPause()
                    } else {
                        model.play(talk: talk)
                    }
                } label: {
                    Label(isPlayingThis ? "Pause" : "Resume", systemImage: isPlayingThis ? "pause.fill" : "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.lacquer)
            }

            if let resume, resume.duration > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: resume.progress)
                        .tint(palette.lacquer)
                    HStack {
                        Text(DhammaFormatting.formatDuration(resume.position))
                        Spacer()
                        Text(DhammaFormatting.formatDuration(resume.duration))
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
                .strokeBorder(palette.rule, lineWidth: 1)
        )
    }

    private struct StatMetric: Identifiable {
        let id: String
        let value: String
        let accent: Color
    }

    private func statsStrip(palette: BaganTheme.Palette) -> some View {
        let items: [StatMetric] = [
            StatMetric(id: "Audio Talks", value: DhammaFormatting.formatNumber(model.summary.audioCount), accent: palette.gold),
            StatMetric(id: "Videos", value: DhammaFormatting.formatNumber(model.summary.videoCount), accent: palette.lacquer),
            StatMetric(id: "eBooks", value: DhammaFormatting.formatNumber(model.summary.ebookCount), accent: palette.sage),
            StatMetric(id: "Teachers", value: DhammaFormatting.formatNumber(model.summary.teacherCount), accent: palette.ink),
        ]

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.value)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(item.accent)
                    Text(item.id)
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(palette.rule, lineWidth: 1)
                )
            }
        }
    }

    private func featuredTeachersSection(palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BaganSectionHeading(title: "Featured Teachers", subtitle: "Trusted voices in the catalogue")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(model.featuredTeachers) { teacher in
                        Button {
                            onSelectTeacher(teacher)
                        } label: {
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
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(height: 32, alignment: .top)
                                Text("\(DhammaFormatting.formatNumber(teacher.talkCount)) talks")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(palette.inkSubtle)
                            }
                            .frame(width: 124)
                            .padding(12)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(palette.rule, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func recentListeningSection(palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BaganSectionHeading(title: "Recent Listening", subtitle: "Synced privately across your Apple devices")

            if model.recentTalks.isEmpty {
                BaganEmptyCard(
                    icon: "waveform",
                    title: "Your listening room is quiet",
                    message: "Explore over 47,000 audio talks, videos, and manuscripts to start listening.",
                    actionTitle: "Browse Explore"
                ) {
                    model.selectedRoute = .explore
                }
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(model.recentTalks.prefix(8)) { talk in
                        TalkRowView(talk: talk, model: model)
                    }
                }
            }
        }
    }
}
