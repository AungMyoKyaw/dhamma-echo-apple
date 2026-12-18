import DhammaCore
import SwiftUI

struct TeacherAvatarView: View {
    let teacherId: Int64
    let teacherName: String
    let size: CGFloat
    var isFeatured: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let seal = BaganTheme.sealTint(for: teacherId, colorScheme: colorScheme)

        Group {
            if let portrait = TeacherPortraitLoader.portraitImage(for: teacherId) {
                portrait
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle().fill(seal.background)
                    Text(MyanmarText.teacherMonogram(teacherName))
                        .font(BaganTheme.monogramFont(size: size * 0.38))
                        .foregroundStyle(seal.foreground)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(isFeatured ? palette.gold : palette.rule, lineWidth: isFeatured ? 1.5 : 1)
        )
    }
}

struct FormatBadgeView: View {
    let talk: Talk
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let colors: (bg: Color, fg: Color) = {
            if !talk.isPlayableNatively && !talk.isEbook {
                return (palette.surfaceSoft, palette.inkSubtle)
            }
            switch talk.kind {
            case .audio: return (palette.goldSoft, palette.gold)
            case .video: return (palette.lacquerSoft, palette.lacquer)
            case .ebook: return (palette.sageSoft, palette.sage)
            case .all: return (palette.surfaceSoft, palette.inkMuted)
            }
        }()

        Text(talk.formatBadge)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(colors.bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .foregroundStyle(colors.fg)
    }
}

struct TalkRowView: View {
    let talk: Talk
    @Bindable var model: AppModel
    var trackNumber: Int?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let isActive = model.playback.currentTalk?.id == talk.id
        let isFav = model.isFavorite(talk.id)
        let downloadRecord = model.userState.downloads[talk.id]
        let downloadProgress = model.downloadManager.activeProgress[talk.id]
        let resume = model.userState.resumes[talk.id]

        HStack(spacing: 12) {
            if let trackNumber, trackNumber > 0 {
                Text("\(trackNumber)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.inkSubtle)
                    .frame(width: 24, alignment: .trailing)
            }

            Button {
                model.play(talk: talk)
            } label: {
                ZStack {
                    Circle()
                        .fill(isActive ? palette.lacquer : palette.surfaceSoft)
                        .frame(width: 34, height: 34)
                    Image(systemName: playIconName(isActive: isActive))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isActive ? palette.onLacquer : iconTint(palette: palette))
                }
            }
            .buttonStyle(.plain)
            .disabled(!talk.isPlayableNatively && talk.formatLowercased != "pdf")

            VStack(alignment: .leading, spacing: 4) {
                Text(talk.displayTitle)
                    .font(.system(size: 14, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? palette.lacquer : palette.ink)
                    .lineSpacing(3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    Text(talk.teacherName)
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)

                    FormatBadgeView(talk: talk)

                    if let duration = talk.duration, !duration.isEmpty {
                        Text(duration)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.inkSubtle)
                    }

                    if let size = talk.fileSize, size > 0 {
                        Text(DhammaFormatting.formatBytes(size))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.inkSubtle)
                    }

                    if downloadRecord != nil {
                        Label("Offline", systemImage: "arrow.down.circle.fill")
                            .labelStyle(.iconOnly)
                            .font(.caption2)
                            .foregroundStyle(palette.sage)
                    }

                    if !talk.isPlayableNatively && talk.formatLowercased != "pdf" {
                        Text("Unsupported")
                            .font(.caption2)
                            .foregroundStyle(palette.inkSubtle)
                    }
                }

                if let resume, resume.progress > 0.02 && resume.progress < 0.98 {
                    ProgressView(value: resume.progress)
                        .tint(palette.lacquer)
                        .controlSize(.mini)
                        .frame(maxWidth: 180)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if let progress = downloadProgress {
                    ProgressView(value: progress)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .tint(palette.sage)
                } else if talk.isDownloadable {
                    Button {
                        if let existing = downloadRecord {
                            Task { await model.downloadManager.removeDownload(talkId: talk.id, record: existing) }
                        } else {
                            model.downloadManager.startDownload(for: talk)
                        }
                    } label: {
                        Image(systemName: downloadRecord != nil ? "checkmark.circle.fill" : "arrow.down.circle")
                            .foregroundStyle(downloadRecord != nil ? palette.sage : palette.inkSubtle)
                    }
                    .buttonStyle(.plain)
                    .help(downloadRecord != nil ? "Remove offline download" : "Download for offline use")
                }

                Button {
                    model.toggleFavorite(talkId: talk.id)
                } label: {
                    Image(systemName: isFav ? "heart.fill" : "heart")
                        .foregroundStyle(isFav ? palette.lacquer : palette.inkSubtle)
                }
                .buttonStyle(.plain)
                .help(isFav ? "Remove from Favorites" : "Save to Favorites")

                Menu {
                    if talk.isPlayableNatively {
                        Button("Play Now", systemImage: "play") {
                            model.play(talk: talk)
                        }
                        Button("Play Next", systemImage: "text.insert") {
                            model.enqueue(talk, playNext: true)
                        }
                        Button("Add to Up Next", systemImage: "text.append") {
                            model.enqueue(talk, playNext: false)
                        }
                    } else if talk.formatLowercased == "pdf" {
                        Button("Read PDF", systemImage: "doc.richtext") {
                            model.openEbook(talk)
                        }
                    }
                    #if os(iOS)
                    if talk.formatLowercased == "mp3" {
                        Button("Send to Apple Watch", systemImage: "applewatch") {
                            model.sendToWatch(talk: talk)
                        }
                    }
                    #endif
                    Divider()
                    Button(isFav ? "Unfavorite" : "Favorite", systemImage: isFav ? "heart.slash" : "heart") {
                        model.toggleFavorite(talkId: talk.id)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(palette.inkSubtle)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isActive ? palette.lacquerSoft.opacity(0.65) : palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isActive ? palette.lacquer.opacity(0.45) : palette.rule, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if talk.isPlayableNatively || talk.formatLowercased == "pdf" {
                model.play(talk: talk)
            }
        }
    }

    private func playIconName(isActive: Bool) -> String {
        if talk.isEbook { return "book.closed" }
        if isActive && model.playback.isPlaying { return "pause.fill" }
        if talk.isVideo { return "play.rectangle.fill" }
        return "play.fill"
    }

    private func iconTint(palette: BaganTheme.Palette) -> Color {
        if !talk.isPlayableNatively && talk.formatLowercased != "pdf" {
            return palette.inkSubtle
        }
        return palette.ink
    }
}

struct BaganSectionHeading: View {
    let title: String
    var subtitle: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(BaganTheme.headingFont(size: 21))
                .foregroundStyle(palette.ink)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(palette.inkMuted)
            }
        }
    }
}

struct BaganEmptyCard: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundStyle(palette.inkSubtle)
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.ink)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(palette.inkMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(palette.lacquer)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.rule, lineWidth: 1)
        )
    }
}
