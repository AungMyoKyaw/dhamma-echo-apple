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
                    .interpolation(.high)
                    .scaledToFill()
                    .background(palette.surfaceSoft)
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
                .strokeBorder(
                    isFeatured ? palette.gold.opacity(colorScheme == .dark ? 0.72 : 0.85) : palette.rule,
                    lineWidth: isFeatured ? 1.5 : 1
                )
        )
        .accessibilityHidden(true)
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
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(colors.bg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .foregroundStyle(colors.fg)
    }
}

/// Crisp hairline progress bar matching Bagan Manuscript visual grammar.
struct BaganProgressTrack: View {
    let progress: Double
    var height: CGFloat = 3
    var tint: Color?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let clamped = min(max(progress.isFinite ? progress : 0, 0), 1)

        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.scrubberTrack)
                Capsule()
                    .fill(tint ?? palette.lacquer)
                    .frame(width: max(0, proxy.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

/// Sleek interactive scrubber for playback position and volume on both macOS and iOS.
struct BaganScrubber: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var isDisabled: Bool = false
    var trackHeight: CGFloat = 4
    var thumbSize: CGFloat = 12
    var alwaysShowThumb: Bool = false
    var accessibilityLabelText: String = "Scrubber"
    var onEditingChanged: ((Bool) -> Void)?

    @State private var isDragging = false
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let span = max(range.upperBound - range.lowerBound, 0.0001)
        let fraction = min(max((value - range.lowerBound) / span, 0), 1)
        let showThumb = !isDisabled && (alwaysShowThumb || isDragging || isHovered)
        let activeTrackHeight = (isDragging || isHovered) && !isDisabled ? trackHeight + 1.5 : trackHeight

        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let knobOffset = width * fraction

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.scrubberTrack)
                    .frame(height: activeTrackHeight)

                Capsule()
                    .fill(isDisabled ? palette.inkSubtle.opacity(0.35) : palette.lacquer)
                    .frame(width: max(0, knobOffset), height: activeTrackHeight)

                if showThumb {
                    Circle()
                        .fill(palette.ink)
                        .frame(width: thumbSize, height: thumbSize)
                        .overlay(
                            Circle()
                                .strokeBorder(palette.surface, lineWidth: 1.5)
                        )
                        .offset(x: min(max(knobOffset - thumbSize / 2, 0), max(0, width - thumbSize)))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard !isDisabled else { return }
                        if !isDragging {
                            isDragging = true
                            onEditingChanged?(true)
                        }
                        let ratio = min(max(gesture.location.x / width, 0), 1)
                        value = range.lowerBound + ratio * span
                    }
                    .onEnded { gesture in
                        guard !isDisabled else { return }
                        let ratio = min(max(gesture.location.x / width, 0), 1)
                        value = range.lowerBound + ratio * span
                        isDragging = false
                        onEditingChanged?(false)
                    }
            )
            #if os(macOS)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovered = hovering
                }
            }
            #endif
        }
        .frame(height: max(thumbSize + 8, 22))
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityValue("\(Int(fraction * 100))%")
        .accessibilityAdjustableAction { direction in
            guard !isDisabled else { return }
            let step = span * 0.05
            switch direction {
            case .increment:
                value = min(range.upperBound, value + step)
            case .decrement:
                value = max(range.lowerBound, value - step)
            @unknown default:
                break
            }
            onEditingChanged?(false)
        }
    }
}

struct TalkRowView: View {
    let talk: Talk
    @Bindable var model: AppModel
    var trackNumber: Int?

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let isActive = model.playback.currentTalk?.id == talk.id
        let isFav = model.isFavorite(talk.id)
        let downloadRecord = model.userState.downloads[talk.id]
        let downloadProgress = model.downloadManager.activeProgress[talk.id]
        let liveProgress = progressFraction(isActive: isActive)
        let canOpen = talk.isPlayableNatively || talk.formatLowercased == "pdf"

        HStack(spacing: 12) {
            if let trackNumber, trackNumber > 0 {
                Text("\(trackNumber)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isActive ? palette.lacquer : palette.inkSubtle)
                    .frame(width: 24, alignment: .trailing)
            }

            playButton(palette: palette, isActive: isActive, canOpen: canOpen)

            VStack(alignment: .leading, spacing: 5) {
                Text(talk.displayTitle)
                    .font(.subheadline.weight(isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? palette.lacquer : palette.ink)
                    .lineSpacing(4)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                metadataStrip(palette: palette, downloadRecord: downloadRecord)

                if let liveProgress {
                    BaganProgressTrack(progress: liveProgress, height: 3)
                        .frame(maxWidth: 180)
                        .padding(.top, 1)
                }
            }

            Spacer(minLength: 8)

            trailingActions(
                palette: palette,
                isFav: isFav,
                downloadRecord: downloadRecord,
                downloadProgress: downloadProgress
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(rowBackground(palette: palette, isActive: isActive))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isActive
                        ? palette.lacquer.opacity(0.45)
                        : (isHovered ? palette.rule.opacity(1.2) : palette.rule),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if canOpen {
                model.toggleOrPlay(talk: talk)
            }
        }
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        #endif
        .contextMenu {
            talkMenuItems(isFav: isFav, downloadRecord: downloadRecord)
        }
    }

    private func playButton(palette: BaganTheme.Palette, isActive: Bool, canOpen: Bool) -> some View {
        #if os(iOS)
        let minHit: CGFloat = 44
        #else
        let minHit: CGFloat = 38
        #endif
        return Button {
            model.toggleOrPlay(talk: talk)
        } label: {
            ZStack {
                Circle()
                    .fill(isActive ? palette.lacquer : (isHovered ? palette.hoverWash : palette.surfaceSoft))
                    .frame(width: 36, height: 36)
                if isActive && model.playback.isBuffering {
                    ProgressView()
                        .controlSize(.small)
                        .tint(palette.onLacquer)
                } else {
                    Image(systemName: playIconName(isActive: isActive))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isActive ? palette.onLacquer : iconTint(palette: palette))
                }
            }
            .frame(minWidth: minHit, minHeight: minHit)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .accessibilityLabel(isActive && model.playback.isPlaying ? "Pause \(talk.displayTitle)" : "Play \(talk.displayTitle)")
    }

    private func metadataStrip(palette: BaganTheme.Palette, downloadRecord: DownloadRecord?) -> some View {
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
    }

    private func trailingActions(
        palette: BaganTheme.Palette,
        isFav: Bool,
        downloadRecord: DownloadRecord?,
        downloadProgress: Double?
    ) -> some View {
        #if os(iOS)
        let actionSize: CGFloat = 44
        #else
        let actionSize: CGFloat = 34
        #endif
        return HStack(spacing: 4) {
            if let progress = downloadProgress {
                ProgressView(value: progress)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                    .tint(palette.sage)
                    .frame(width: actionSize, height: actionSize)
            } else if talk.isDownloadable {
                Button {
                    if let existing = downloadRecord {
                        Task { await model.downloadManager.removeDownload(talkId: talk.id, record: existing) }
                    } else {
                        model.downloadManager.startDownload(for: talk)
                    }
                } label: {
                    Image(systemName: downloadRecord != nil ? "checkmark.circle.fill" : "arrow.down.circle")
                        .font(.callout)
                        .foregroundStyle(downloadRecord != nil ? palette.sage : palette.inkSubtle)
                        .frame(width: actionSize, height: actionSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(downloadRecord != nil ? "Remove offline download" : "Download for offline use")
                .accessibilityLabel(downloadRecord != nil ? "Remove offline download" : "Download for offline use")
            }

            Button {
                model.toggleFavorite(talkId: talk.id)
            } label: {
                Image(systemName: isFav ? "heart.fill" : "heart")
                    .font(.callout)
                    .foregroundStyle(isFav ? palette.lacquer : palette.inkSubtle)
                    .frame(width: actionSize, height: actionSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isFav ? "Remove from Favorites" : "Save to Favorites")
            .accessibilityLabel(isFav ? "Remove from Favorites" : "Save to Favorites")

            Menu {
                talkMenuItems(isFav: isFav, downloadRecord: downloadRecord)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline)
                    .foregroundStyle(palette.inkSubtle)
                    .frame(width: actionSize, height: actionSize)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("More actions")
        }
    }

    @ViewBuilder
    private func talkMenuItems(isFav: Bool, downloadRecord: DownloadRecord?) -> some View {
        let isActive = model.playback.currentTalk?.id == talk.id
        if talk.isPlayableNatively {
            Button(
                isActive && model.playback.isPlaying ? "Pause" : "Play Now",
                systemImage: isActive && model.playback.isPlaying ? "pause" : "play"
            ) {
                model.toggleOrPlay(talk: talk)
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

        if talk.isDownloadable {
            if let existing = downloadRecord {
                Button("Remove Download", systemImage: "trash", role: .destructive) {
                    Task { await model.downloadManager.removeDownload(talkId: talk.id, record: existing) }
                }
            } else {
                Button("Download Offline", systemImage: "arrow.down.circle") {
                    model.downloadManager.startDownload(for: talk)
                }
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

        Button(isFav ? "Remove from Favorites" : "Save to Favorites", systemImage: isFav ? "heart.slash" : "heart") {
            model.toggleFavorite(talkId: talk.id)
        }
    }

    private func rowBackground(palette: BaganTheme.Palette, isActive: Bool) -> some View {
        let fill: Color = if isActive {
            palette.lacquerSoft.opacity(0.65)
        } else if isHovered {
            palette.surfaceSoft
        } else {
            palette.surface
        }
        return RoundedRectangle(cornerRadius: 11, style: .continuous).fill(fill)
    }

    private func progressFraction(isActive: Bool) -> Double? {
        if isActive && model.playback.duration > 0 {
            let ratio = model.playback.currentTime / model.playback.duration
            return ratio > 0.005 ? min(ratio, 1) : nil
        }
        if let resume = model.userState.resumes[talk.id], resume.progress > 0.02 && resume.progress < 0.98 {
            return resume.progress
        }
        return nil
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
    var actionTitle: String?
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(BaganTheme.headingFont(size: 20))
                    .foregroundStyle(palette.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                }
            }
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.lacquer)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.inkSubtle)
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.ink)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(palette.inkMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(BaganPrimaryButtonStyle())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 32)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.rule, lineWidth: 1)
        )
    }
}
