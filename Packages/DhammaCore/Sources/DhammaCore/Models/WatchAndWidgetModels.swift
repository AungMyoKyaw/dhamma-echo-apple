#if os(iOS) && canImport(ActivityKit)
import ActivityKit
#endif
import Foundation

/// Compact metadata sent from iPhone to Apple Watch (Watch does not bundle ~33.4 MB dhamma.db).
public struct WatchTrackMetadata: Identifiable, Hashable, Codable, Sendable {
    public let id: Int64
    public let title: String
    public let teacherName: String
    public let format: String
    public let durationText: String?
    public let streamURLString: String?
    public let resumePosition: Double
    public let resumeDuration: Double
    public let updatedAt: Int64

    public init(
        id: Int64,
        title: String,
        teacherName: String,
        format: String,
        durationText: String? = nil,
        streamURLString: String? = nil,
        resumePosition: Double = 0,
        resumeDuration: Double = 0,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.id = id
        self.title = title
        self.teacherName = teacherName
        self.format = format
        self.durationText = durationText
        self.streamURLString = streamURLString
        self.resumePosition = resumePosition
        self.resumeDuration = resumeDuration
        self.updatedAt = updatedAt
    }

    public init(talk: Talk, resume: ResumeEntry? = nil) {
        self.id = talk.id
        self.title = talk.displayTitle
        self.teacherName = talk.teacherName
        self.format = talk.formatLowercased
        self.durationText = talk.duration
        self.streamURLString = talk.mediaURLCandidates.first?.absoluteString
        self.resumePosition = resume?.position ?? 0
        self.resumeDuration = resume?.duration ?? 0
        self.updatedAt = resume?.updatedAt ?? Int64(Date().timeIntervalSince1970)
    }

    public var progress: Double {
        guard resumeDuration > 0 else { return 0 }
        return min(max(resumePosition / resumeDuration, 0), 1)
    }
}

public struct WatchLibrarySnapshot: Equatable, Codable, Sendable {
    public let generatedAt: Int64
    public let currentTalk: WatchTrackMetadata?
    public let recent: [WatchTrackMetadata]
    public let favorites: [WatchTrackMetadata]
    public let queue: [WatchTrackMetadata]
    public let isPhonePlaying: Bool
    public let playbackRate: Float
    public let repeatMode: RepeatMode

    public static let empty = WatchLibrarySnapshot(
        generatedAt: 0,
        currentTalk: nil,
        recent: [],
        favorites: [],
        queue: [],
        isPhonePlaying: false,
        playbackRate: 1.0,
        repeatMode: .off
    )

    public init(
        generatedAt: Int64,
        currentTalk: WatchTrackMetadata?,
        recent: [WatchTrackMetadata],
        favorites: [WatchTrackMetadata],
        queue: [WatchTrackMetadata],
        isPhonePlaying: Bool,
        playbackRate: Float = 1.0,
        repeatMode: RepeatMode = .off
    ) {
        self.generatedAt = generatedAt
        self.currentTalk = currentTalk
        self.recent = recent
        self.favorites = favorites
        self.queue = queue
        self.isPhonePlaying = isPhonePlaying
        self.playbackRate = playbackRate
        self.repeatMode = repeatMode
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.generatedAt = try container.decode(Int64.self, forKey: .generatedAt)
        self.currentTalk = try container.decodeIfPresent(WatchTrackMetadata.self, forKey: .currentTalk)
        self.recent = try container.decodeIfPresent([WatchTrackMetadata].self, forKey: .recent) ?? []
        self.favorites = try container.decodeIfPresent([WatchTrackMetadata].self, forKey: .favorites) ?? []
        self.queue = try container.decodeIfPresent([WatchTrackMetadata].self, forKey: .queue) ?? []
        self.isPhonePlaying = try container.decodeIfPresent(Bool.self, forKey: .isPhonePlaying) ?? false
        self.playbackRate = try container.decodeIfPresent(Float.self, forKey: .playbackRate) ?? 1.0
        self.repeatMode = try container.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .off
    }
}

public struct WidgetFeaturedDiscourse: Identifiable, Equatable, Codable, Sendable {
    public let id: Int64
    public let title: String
    public let teacher: String

    public init(id: Int64, title: String, teacher: String) {
        self.id = id
        self.title = title
        self.teacher = teacher
    }
}

public struct WidgetResumeSnapshot: Equatable, Codable, Sendable {
    public let talkId: Int64
    public let title: String
    public let teacherName: String
    public let position: Double
    public let duration: Double
    public let isPlaying: Bool
    public let updatedAt: Date

    public init(
        talkId: Int64,
        title: String,
        teacherName: String,
        position: Double,
        duration: Double,
        isPlaying: Bool,
        updatedAt: Date = Date()
    ) {
        self.talkId = talkId
        self.title = title
        self.teacherName = teacherName
        self.position = position
        self.duration = duration
        self.isPlaying = isPlaying
        self.updatedAt = updatedAt
    }

    public var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }
}

public enum WatchRemoteCommand: String, Codable, Sendable {
    case playPause
    case skipForward
    case skipBackward
    case nextTrack
    case playTalk
}

public enum AppStoragePaths {
    public static func sharedContainerDirectory() -> URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppIdentifiers.appGroupIdentifier
        ) {
            do {
                try FileManager.default.createDirectory(at: groupURL, withIntermediateDirectories: true)
                return groupURL
            } catch {
                // Fall back to Application Support when running unsigned/CLI hosts denied Group Container access.
            }
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("DhammaEcho", isDirectory: true)
    }

    public static func userStateDatabaseURL() -> URL {
        let dir = sharedContainerDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.sqlite")
    }

    public static func downloadsDirectory() -> URL {
        let dir = sharedContainerDirectory().appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func widgetSnapshotURL() -> URL {
        let dir = sharedContainerDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(AppIdentifiers.widgetSnapshotFileName)
    }

    public static func widgetFeaturedURL() -> URL {
        let dir = sharedContainerDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(AppIdentifiers.widgetFeaturedFileName)
    }

    public static func widgetActionURL() -> URL {
        let dir = sharedContainerDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(AppIdentifiers.widgetActionFileName)
    }

    public static func watchSnapshotURL() -> URL {
        let dir = sharedContainerDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(AppIdentifiers.watchLibrarySnapshotFileName)
    }
}

#if os(iOS) && canImport(ActivityKit)
public struct DhammaSessionActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public let title: String
        public let subtitle: String
        public let endDate: Date

        public init(title: String, subtitle: String, endDate: Date) {
            self.title = title
            self.subtitle = subtitle
            self.endDate = endDate
        }
    }

    public let sessionKind: String

    public init(sessionKind: String) {
        self.sessionKind = sessionKind
    }
}
#endif
