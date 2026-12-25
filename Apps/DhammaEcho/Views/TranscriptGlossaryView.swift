import DhammaCore
import SwiftUI

struct TranscriptGlossaryView: View {
    let talk: Talk?
    @Bindable var model: AppModel
    @State private var tab = 0
    @State private var glossaryQuery = ""
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(alignment: .leading, spacing: 12) {
            Picker("Study Aid", selection: $tab) {
                Text("Glossary").tag(0)
                Text("Transcript").tag(1)
            }
            .pickerStyle(.segmented)

            if tab == 0 {
                glossaryPane(palette: palette)
            } else {
                transcriptPane(palette: palette)
            }
        }
    }

    private func glossaryPane(palette: BaganTheme.Palette) -> some View {
        let detected = talk.map { DhammaGlossary.matchingTerms(in: $0.displayTitle) } ?? []
        let filtered = DhammaGlossary.search(glossaryQuery)

        return VStack(alignment: .leading, spacing: 10) {
            BaganInlineFilterField(placeholder: "Search Pāli, Myanmar, or English term…", text: $glossaryQuery)

            if glossaryQuery.isEmpty && !detected.isEmpty {
                Text("In This Talk")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.gold)
                ForEach(detected) { entry in
                    glossaryCard(entry, palette: palette, highlighted: true)
                }
            }

            ForEach(filtered) { entry in
                glossaryCard(entry, palette: palette, highlighted: false)
            }
        }
    }

    private func glossaryCard(_ entry: DhammaGlossaryEntry, palette: BaganTheme.Palette, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.pali)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(highlighted ? palette.gold : palette.ink)
                Text(entry.myanmar)
                    .font(.caption)
                    .foregroundStyle(palette.lacquer)
                    .myanmarScriptSafeLine()
                Spacer()
                Text(entry.english)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.inkMuted)
            }
            Text(entry.definition)
                .font(.caption)
                .foregroundStyle(palette.inkMuted)
                .lineSpacing(3)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            highlighted ? palette.goldSoft.opacity(0.6) : palette.surface,
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(highlighted ? palette.gold.opacity(0.45) : palette.rule, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func transcriptPane(palette: BaganTheme.Palette) -> some View {
        if let talk {
            let segments = model.transcriptManager.loadCachedTranscript(for: talk.id)
            let localURL = model.downloadManager.localFileURL(forTalkId: talk.id, downloads: model.userState.downloads)

            if model.transcriptManager.activeTalkId == talk.id {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(model.transcriptManager.statusMessage ?? "Transcribing locally…")
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                }
                .padding(.vertical, 8)
            } else if segments.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Generate a local, offline transcript from a downloaded MP3 using Apple's on-device speech engine.")
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                    if let status = model.transcriptManager.statusMessage {
                        Text(status)
                            .font(.caption2)
                            .foregroundStyle(palette.inkSubtle)
                    }
                    Button {
                        if let localURL {
                            Task { await model.transcriptManager.transcribeOffline(talk: talk, localFileURL: localURL) }
                        } else {
                            model.downloadManager.startDownload(for: talk)
                            model.showToast("Downloading MP3 first for offline transcription…")
                        }
                    } label: {
                        Label(
                            localURL != nil ? "Transcribe Offline" : "Download MP3 First",
                            systemImage: "waveform.badge.magnifyingglass"
                        )
                    }
                    .buttonStyle(BaganSecondaryButtonStyle(compact: true))
                }
                .padding(12)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(palette.rule, lineWidth: 1))
            } else {
                VStack(spacing: 6) {
                    ForEach(segments) { seg in
                        Button {
                            model.playback.seek(to: seg.startTime)
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Text(DhammaFormatting.formatDuration(seg.startTime))
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(palette.lacquer)
                                    .frame(width: 44, alignment: .leading)
                                Text(seg.text)
                                    .font(.caption)
                                    .foregroundStyle(palette.ink)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(8)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.rule, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        } else {
            Text("Start playing an audio talk to view or generate its offline transcript.")
                .font(.caption)
                .foregroundStyle(palette.inkMuted)
        }
    }
}
