import DhammaCore
import SwiftUI
import WidgetKit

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
                title: "Metta Bhavana Discourse",
                teacherName: "Mogok Sayadaw",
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

struct FeaturedDiscourse: Sendable {
    let id: Int64
    let title: String
    let teacher: String
}

struct FeaturedDiscourseEntry: TimelineEntry {
    let date: Date
    let discourse: FeaturedDiscourse
}

struct FeaturedDiscourseProvider: TimelineProvider {
    private static let curated: [FeaturedDiscourse] = [
        FeaturedDiscourse(id: 7283, title: "Vipassana & Dependent Origination", teacher: "Mogok Sayadaw"),
        FeaturedDiscourse(id: 20099, title: "Mindfulness in Daily Life", teacher: "Sayadaw U Jotika"),
        FeaturedDiscourse(id: 2576, title: "Abhidhamma Foundations", teacher: "Dr. Nandamalabhivamsa"),
        FeaturedDiscourse(id: 15183, title: "Loving-Kindness Meditation", teacher: "Chanmyay Sayadaw"),
    ]

    func placeholder(in context: Context) -> FeaturedDiscourseEntry {
        FeaturedDiscourseEntry(date: Date(), discourse: Self.curated[0])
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

    private func dailyDiscourse() -> FeaturedDiscourse {
        let dayOfYear = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        return Self.curated[dayOfYear % Self.curated.count]
    }
}

struct ContinueListeningWidgetView: View {
    let entry: ResumeEntry
    private let lacquer = Color(red: 0.62, green: 0.24, blue: 0.13)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "waveform")
                    .foregroundStyle(lacquer)
                Text("Continue Listening")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(lacquer)
            }
            if let snap = entry.snapshot {
                Text(snap.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(snap.teacherName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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

struct FeaturedDiscourseWidgetView: View {
    let entry: FeaturedDiscourseEntry
    private let gold = Color(red: 0.48, green: 0.35, blue: 0.12)

    var body: some View {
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
            Spacer(minLength: 0)
            Text(entry.discourse.teacher)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(URL(string: "dhammaecho://talk/\(entry.discourse.id)"))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct DhammaEchoWidgetBundle: WidgetBundle {
    var body: some Widget {
        ContinueListeningWidget()
        FeaturedDiscourseWidget()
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
