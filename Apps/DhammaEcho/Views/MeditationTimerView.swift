import DhammaCore
import SwiftUI

struct MeditationTimerView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private let presets = [5, 10, 15, 20, 30, 45, 60]
    private let intervals = [0, 5, 10, 15]

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let timer = model.meditation

        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    timerDisplay(timer: timer, palette: palette)

                    if !timer.isRunning {
                        setupControls(timer: timer, palette: palette)
                    }

                    actionButtons(timer: timer, palette: palette)

                    if !model.userState.meditationSessions.isEmpty {
                        sessionHistorySection(palette: palette)
                    }
                }
                .padding(20)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(palette.paper)
            .navigationTitle("Silent Sitting")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 540)
        #endif
    }

    private func timerDisplay(timer: MeditationController, palette: BaganTheme.Palette) -> some View {
        let progress: Double = timer.isRunning && timer.totalSeconds > 0
            ? max(0, min(1, 1.0 - (timer.remainingSeconds / timer.totalSeconds)))
            : 0
        let displaySeconds = timer.isRunning ? timer.remainingSeconds : TimeInterval(timer.durationMinutes * 60)

        return ZStack {
            Circle()
                .stroke(palette.scrubberTrack, lineWidth: 8)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(palette.gold, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 6) {
                Image(systemName: "bell.fill")
                    .font(.title3)
                    .foregroundStyle(palette.gold)
                Text(DhammaFormatting.formatDuration(displaySeconds))
                    .font(BaganTheme.displayFont(size: 38).monospacedDigit())
                    .foregroundStyle(palette.ink)
                Text(timer.isRunning ? "Breathing quietly" : "Burmese kyizi bell")
                    .font(.caption)
                    .foregroundStyle(palette.inkMuted)
            }
        }
        .frame(width: 220, height: 220)
        .padding(.top, 8)
    }

    private func setupControls(timer: MeditationController, palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Duration")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.inkMuted)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets, id: \.self) { mins in
                            BaganFilterPill(
                                title: "\(mins)m",
                                isActive: timer.durationMinutes == mins
                            ) {
                                timer.durationMinutes = mins
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Interval Bell")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.inkMuted)
                HStack(spacing: 8) {
                    ForEach(intervals, id: \.self) { mins in
                        BaganFilterPill(
                            title: mins == 0 ? "None" : "Every \(mins)m",
                            isActive: timer.intervalMinutes == mins
                        ) {
                            timer.intervalMinutes = mins
                        }
                    }
                }
            }

            Toggle(
                "Start silent sitting after talk ends",
                isOn: Binding(
                    get: { timer.sitAfterTalkEnabled },
                    set: { timer.sitAfterTalkEnabled = $0 }
                )
            )
            .font(.subheadline)
            .padding(12)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.rule, lineWidth: 1))
        }
    }

    private func actionButtons(timer: MeditationController, palette: BaganTheme.Palette) -> some View {
        HStack(spacing: 12) {
            if timer.isRunning {
                Button("End Sitting") {
                    timer.stop(savePartial: true)
                }
                .buttonStyle(BaganSecondaryButtonStyle())
            } else {
                Button("Preview Bell", systemImage: "bell") {
                    timer.playKyiziBell()
                }
                .buttonStyle(BaganSecondaryButtonStyle())

                Button("Begin Sitting", systemImage: "play.fill") {
                    if model.playback.isPlaying {
                        model.playback.pause()
                    }
                    timer.start(talkId: model.playback.currentTalk?.id)
                }
                .buttonStyle(BaganPrimaryButtonStyle())
            }
        }
    }

    private func sessionHistorySection(palette: BaganTheme.Palette) -> some View {
        let totalMinutes = model.userState.meditationSessions.reduce(0) { $0 + $1.durationSeconds } / 60
        return VStack(alignment: .leading, spacing: 10) {
            BaganSectionHeading(
                title: "Recent Sittings",
                subtitle: "\(model.userState.meditationSessions.count) sessions · \(totalMinutes) min total"
            )
            VStack(spacing: 6) {
                ForEach(model.userState.meditationSessions.prefix(10)) { session in
                    HStack {
                        Image(systemName: "leaf.fill")
                            .font(.caption)
                            .foregroundStyle(palette.sage)
                        Text("\(session.durationSeconds / 60) min")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.ink)
                        Spacer()
                        Text(Date(timeIntervalSince1970: TimeInterval(session.completedAt))
                            .formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(palette.inkSubtle)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(palette.rule, lineWidth: 1))
                }
            }
        }
    }
}
