#if os(iOS) && canImport(ActivityKit)
import ActivityKit
#endif
import AppIntents
import DhammaCore
import SwiftUI
import WidgetKit

// MARK: - Interactive Widget Intents

struct ToggleWidgetPlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause Dhamma Echo"
    static let description = IntentDescription("Toggle playback of your current Dhamma discourse.")

    func perform() async throws -> some IntentResult {
        try? Data("toggle".utf8).write(to: AppStoragePaths.widgetActionURL(), options: .atomic)
        let snapshotURL = AppStoragePaths.widgetSnapshotURL()
        if let data = try? Data(contentsOf: snapshotURL),
           let snap = try? JSONDecoder().decode(WidgetResumeSnapshot.self, from: data) {
            let updated = WidgetResumeSnapshot(
                talkId: snap.talkId,
                title: snap.title,
                teacherName: snap.teacherName,
                position: snap.position,
                duration: snap.duration,
                isPlaying: !snap.isPlaying,
                updatedAt: Date()
            )
            if let encoded = try? JSONEncoder().encode(updated) {
                try? encoded.write(to: snapshotURL, options: .atomic)
            }
        }
        let name = CFNotificationName("com.aungmyokyaw.dhammaecho.widgetAction" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct SkipWidgetForwardIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Skip Forward 15 Seconds"
    static let description = IntentDescription("Skip forward 15 seconds in Dhamma Echo.")

    func perform() async throws -> some IntentResult {
        try? Data("skipForward".utf8).write(to: AppStoragePaths.widgetActionURL(), options: .atomic)
        let name = CFNotificationName("com.aungmyokyaw.dhammaecho.widgetAction" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
        return .result()
    }
}

// MARK: - Adaptive Bagan Accents

private enum WidgetPalette {
    static func lacquer(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.890, green: 0.541, blue: 0.420) // #E38A6B
            : Color(red: 0.620, green: 0.239, blue: 0.125) // #9E3D20
    }

    static func gold(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.831, green: 0.690, blue: 0.416) // #D4B06A
            : Color(red: 0.478, green: 0.353, blue: 0.118) // #7A5A1E
    }
}

// MARK: - Continue Listening Widget

struct ResumeEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetResumeSnapshot?
}

struct ContinueListeningProvider: TimelineProvider {
    func placeholder(in context: Context) -> ResumeEntry {
        ResumeEntry(
            date: Date(),
            snapshot: WidgetResumeSnapshot(
                talkId: 7283,
                title: "၁။ ကာယမီမံ အလုပ်ပေးတရားတော်",
                teacherName: "မိုးကုတ်ဆရာတော်ဘုရားကြီး",
                position: 620,
                duration: 2400,
                isPlaying: false
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ResumeEntry) -> Void) {
        completion(ResumeEntry(date: Date(), snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ResumeEntry>) -> Void) {
        let entry = ResumeEntry(date: Date(), snapshot: loadSnapshot())
        let refresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }

    private func loadSnapshot() -> WidgetResumeSnapshot? {
        guard let data = try? Data(contentsOf: AppStoragePaths.widgetSnapshotURL()) else { return nil }
        return try? JSONDecoder().decode(WidgetResumeSnapshot.self, from: data)
    }
}

struct ContinueListeningWidgetView: View {
    let entry: ResumeEntry
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let lacquer = WidgetPalette.lacquer(for: colorScheme)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "waveform")
                    .foregroundStyle(lacquer)
                Text("Continue Listening")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(lacquer)
                Spacer(minLength: 0)
                if family == .systemMedium, entry.snapshot != nil {
                    HStack(spacing: 6) {
                        Button(intent: ToggleWidgetPlaybackIntent()) {
                            Image(systemName: entry.snapshot?.isPlaying == true ? "pause.fill" : "play.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(lacquer)
                                .padding(6)
                                .background(lacquer.opacity(0.14), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button(intent: SkipWidgetForwardIntent()) {
                            Image(systemName: "goforward.15")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(lacquer)
                                .padding(6)
                                .background(lacquer.opacity(0.14), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let snap = entry.snapshot {
                Text(snap.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .padding(.vertical, 1)
                Text(snap.teacherName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.vertical, 1)
                Spacer(minLength: 0)
                if snap.duration > 0 {
                    ProgressView(value: snap.progress)
                        .tint(lacquer)
                }
            } else {
                Text("Open Dhamma Echo to begin listening.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(URL(string: "dhammaecho://resume"))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

// MARK: - Featured Discourse Widget

struct FeaturedDiscourseEntry: TimelineEntry {
    let date: Date
    let discourse: WidgetFeaturedDiscourse
}

struct FeaturedDiscourseProvider: TimelineProvider {
    /// Verbatim titles and teacher names verified directly from `Resources/dhamma.db`.
    private static let fallbackCurated: [WidgetFeaturedDiscourse] = [
        WidgetFeaturedDiscourse(
            id: 7283,
            title: "၁။ ကာယမီမံ အလုပ်ပေးတရားတော်",
            teacher: "မိုးကုတ်ဆရာတော်ဘုရားကြီး"
        ),
        WidgetFeaturedDiscourse(
            id: 20099,
            title: "26 February 2017 (Singapore)",
            teacher: "ဆရာတော်ဦးဇောတိက (မဟာမြိုင်တောရ)"
        ),
        WidgetFeaturedDiscourse(
            id: 2576,
            title: "မဟာသတိပဋ္ဌာနသုတ် (၁)",
            teacher: "ပါမောက္ခချုပ်ဆရာတော်ကြီး ဘဒ္ဒန္တ ဒေါက်တာ နန္ဒမာလာဘိဝံသ"
        ),
        WidgetFeaturedDiscourse(
            id: 15183,
            title: "၁။ ဝိပဿနာအလုပ်ပေး တရားတော်",
            teacher: "ဖားအောက်တောရဆရာတော်ကြီး ဘဒ္ဒန္တအာစိဏ္ဏ"
        ),
    ]

    func placeholder(in context: Context) -> FeaturedDiscourseEntry {
        FeaturedDiscourseEntry(date: Date(), discourse: Self.fallbackCurated[0])
    }

    func getSnapshot(in context: Context, completion: @escaping (FeaturedDiscourseEntry) -> Void) {
        completion(FeaturedDiscourseEntry(date: Date(), discourse: dailyDiscourse()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FeaturedDiscourseEntry>) -> Void) {
        let entry = FeaturedDiscourseEntry(date: Date(), discourse: dailyDiscourse())
        let tomorrow = Calendar.current.nextDate(
            after: Date(),
            matching: DateComponents(hour: 6),
            matchingPolicy: .nextTime
        ) ?? Date().addingTimeInterval(86_400)
        completion(Timeline(entries: [entry], policy: .after(tomorrow)))
    }

    private func loadCurated() -> [WidgetFeaturedDiscourse] {
        if let data = try? Data(contentsOf: AppStoragePaths.widgetFeaturedURL()),
           let decoded = try? JSONDecoder().decode([WidgetFeaturedDiscourse].self, from: data),
           !decoded.isEmpty {
            return decoded
        }
        return Self.fallbackCurated
    }

    private func dailyDiscourse() -> WidgetFeaturedDiscourse {
        let list = loadCurated()
        let dayOfYear = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        return list[dayOfYear % list.count]
    }
}

struct FeaturedDiscourseWidgetView: View {
    let entry: FeaturedDiscourseEntry
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let gold = WidgetPalette.gold(for: colorScheme)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "star.fill")
                    .foregroundStyle(gold)
                Text("Featured Discourse")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(gold)
            }
            Text(entry.discourse.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
                .padding(.vertical, 1)
            Spacer(minLength: 0)
            Text(entry.discourse.teacher)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .padding(.vertical, 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(URL(string: "dhammaecho://talk/\(entry.discourse.id)"))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

// MARK: - iOS 26 Control Center Toggle

#if os(iOS)
struct DhammaEchoPlayControlWidget: ControlWidget {
    static let kind = "com.aungmyokyaw.dhammaecho.control.playpause"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: ToggleWidgetPlaybackIntent()) {
                Label("Dhamma Echo", systemImage: "playpause.fill")
            }
        }
        .displayName("Dhamma Echo Play/Pause")
        .description("Quickly play or pause your current Dhamma discourse.")
    }
}
#endif

#if os(iOS) && canImport(ActivityKit)
struct DhammaSessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DhammaSessionActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: context.attributes.sessionKind == "meditation" ? "bell.fill" : "moon.fill")
                    .foregroundStyle(Color(red: 0.890, green: 0.541, blue: 0.420))
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(context.state.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(timerInterval: Date()...max(Date(), context.state.endDate), countsDown: true)
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Color(red: 0.831, green: 0.690, blue: 0.416))
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.attributes.sessionKind == "meditation" ? "bell.fill" : "moon.fill")
                        .foregroundStyle(Color(red: 0.890, green: 0.541, blue: 0.420))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.caption.weight(.semibold)).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: Date()...max(Date(), context.state.endDate), countsDown: true)
                        .font(.caption.monospacedDigit())
                }
            } compactLeading: {
                Image(systemName: context.attributes.sessionKind == "meditation" ? "bell.fill" : "moon.fill")
                    .foregroundStyle(Color(red: 0.890, green: 0.541, blue: 0.420))
            } compactTrailing: {
                Text(timerInterval: Date()...max(Date(), context.state.endDate), countsDown: true)
                    .font(.caption2.monospacedDigit())
            } minimal: {
                Image(systemName: "waveform")
                    .foregroundStyle(Color(red: 0.890, green: 0.541, blue: 0.420))
            }
        }
    }
}
#endif

// MARK: - Bundle

@main
struct DhammaEchoWidgetBundle: WidgetBundle {
    var body: some Widget {
        ContinueListeningWidget()
        FeaturedDiscourseWidget()
        #if os(iOS)
        DhammaEchoPlayControlWidget()
        #endif
        #if os(iOS) && canImport(ActivityKit)
        DhammaSessionLiveActivity()
        #endif
    }
}

struct ContinueListeningWidget: Widget {
    let kind = "DhammaEchoContinueListeningWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ContinueListeningProvider()) { entry in
            ContinueListeningWidgetView(entry: entry)
        }
        .configurationDisplayName("Continue Listening")
        .description("Resume your latest Dhamma Echo discourse.")
        .supportedFamilies(supportedFamilies)
    }

    private var supportedFamilies: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .accessoryRectangular]
        #else
        [.systemSmall, .systemMedium]
        #endif
    }
}

struct FeaturedDiscourseWidget: Widget {
    let kind = "DhammaEchoFeaturedDiscourseWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FeaturedDiscourseProvider()) { entry in
            FeaturedDiscourseWidgetView(entry: entry)
        }
        .configurationDisplayName("Featured Discourse")
        .description("A daily discourse from featured Dhamma teachers.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
