import DhammaCore
import SwiftUI
import WidgetKit

struct ResumeWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetResumeSnapshot?
}

struct ResumeTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ResumeWidgetEntry {
        ResumeWidgetEntry(
            date: Date(),
            snapshot: WidgetResumeSnapshot(
                talkId: 1,
                title: "Metta Bhavana Discourse",
                teacherName: "Sayadaw U Jotika",
                position: 620,
                duration: 2400,
                isPlaying: false
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ResumeWidgetEntry) -> Void) {
        completion(ResumeWidgetEntry(date: Date(), snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ResumeWidgetEntry>) -> Void) {
        let entry = ResumeWidgetEntry(date: Date(), snapshot: loadSnapshot())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadSnapshot() -> WidgetResumeSnapshot? {
        if let data = try? Data(contentsOf: AppStoragePaths.widgetSnapshotURL()),
           let snapshot = try? JSONDecoder().decode(WidgetResumeSnapshot.self, from: data) {
            return snapshot
        }
        guard let watchData = try? Data(contentsOf: AppStoragePaths.watchSnapshotURL()),
              let watchSnap = try? JSONDecoder().decode(WatchLibrarySnapshot.self, from: watchData),
              let track = watchSnap.currentTalk ?? watchSnap.recent.first else {
            return nil
        }
        return WidgetResumeSnapshot(
            talkId: track.id,
            title: track.title,
            teacherName: track.teacherName,
            position: track.resumePosition,
            duration: track.resumeDuration,
            isPlaying: watchSnap.isPhonePlaying,
            updatedAt: Date()
        )
    }
}

struct ResumeWidgetView: View {
    let entry: ResumeWidgetEntry
    @Environment(\.widgetFamily) private var family

    private let lacquer = Color(red: 0.89, green: 0.54, blue: 0.42)

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: entry.snapshot?.isPlaying == true ? "waveform" : "headphones")
                        .font(.title3)
                        .foregroundStyle(lacquer)
                }
            case .accessoryInline:
                Label(entry.snapshot?.title ?? "Dhamma Echo", systemImage: "headphones")
            default:
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "headphones")
                            .foregroundStyle(lacquer)
                        Text("Dhamma Echo")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(lacquer)
                    }
                    if let snap = entry.snapshot {
                        Text(snap.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text(snap.teacherName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if snap.duration > 0 {
                            ProgressView(value: snap.progress)
                                .tint(lacquer)
                        }
                    } else {
                        Text("Tap to resume listening")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .widgetURL(URL(string: "dhammaecho://resume"))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct DhammaEchoWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        DhammaEchoResumeWidget()
    }
}

struct DhammaEchoResumeWidget: Widget {
    let kind = "DhammaEchoResumeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ResumeTimelineProvider()) { entry in
            ResumeWidgetView(entry: entry)
        }
        .configurationDisplayName("Continue Listening")
        .description("Quickly resume your latest Dhamma talk on Apple Watch.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}
