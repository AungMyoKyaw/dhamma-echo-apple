import Foundation

public enum AppIdentifiers {
    public static let bundleIdentifier = "com.aungmyokyaw.dhammaecho"
    public static let watchBundleIdentifier = "com.aungmyokyaw.dhammaecho.watchkitapp"
    #if os(macOS)
    public static let appGroupIdentifier = "ZSQUH7GKC5.group.com.aungmyokyaw.dhammaecho"
    #else
    public static let appGroupIdentifier = "group.com.aungmyokyaw.dhammaecho"
    #endif
    public static let cloudKitContainerIdentifier = "iCloud.com.aungmyokyaw.dhammaecho"
    public static let widgetSnapshotFileName = "widget-resume-snapshot.json"
    public static let widgetFeaturedFileName = "widget-featured-discourses.json"
    public static let widgetActionFileName = "widget-pending-action.json"
    public static let watchLibrarySnapshotFileName = "watch-library-snapshot.json"
}

public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case system
    case english
    case myanmar

    public var id: String { rawValue }

    public func label(for locale: Locale) -> String {
        switch self {
        case .system: DhammaLocalization.text("System", my: "စနစ်အတိုင်း", locale: locale)
        case .english: "English"
        case .myanmar: "မြန်မာ"
        }
    }

    public var label: String {
        label(for: .autoupdatingCurrent)
    }

    public var locale: Locale {
        switch self {
        case .system: Locale.autoupdatingCurrent
        case .english: Locale(identifier: "en")
        case .myanmar: Locale(identifier: "my")
        }
    }
}

public enum ThemePreference: String, CaseIterable, Codable, Sendable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public func label(for locale: Locale) -> String {
        switch self {
        case .system: DhammaLocalization.text("System", my: "စနစ်အတိုင်း", locale: locale)
        case .light: DhammaLocalization.text("Raw Cotton (Light)", my: "ချည်ကြမ်းဖြူ (အလင်း)", locale: locale)
        case .dark: DhammaLocalization.text("Monastic Lacquer (Dark)", my: "ယွန်းနက် (အမှောင်)", locale: locale)
        }
    }

    public var label: String {
        label(for: .autoupdatingCurrent)
    }
}

public enum RepeatMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case off
    case one
    case all

    public var id: String { rawValue }

    public var next: RepeatMode {
        switch self {
        case .off: .one
        case .one: .all
        case .all: .off
        }
    }

    public func label(for locale: Locale) -> String {
        switch self {
        case .off: DhammaLocalization.text("Repeat Off", my: "ပြန်မဖွင့်", locale: locale)
        case .one: DhammaLocalization.text("Repeat Talk", my: "တစ်ပုဒ်ပြန်ဖွင့်", locale: locale)
        case .all: DhammaLocalization.text("Repeat Queue", my: "စာရင်းလုံးပြန်ဖွင့်", locale: locale)
        }
    }

    public var label: String {
        label(for: .autoupdatingCurrent)
    }

    public var systemImage: String {
        switch self {
        case .off: "repeat"
        case .one: "repeat.1"
        case .all: "repeat"
        }
    }
}

public enum SleepTimerOption: Equatable, Hashable, Sendable, Identifiable {
    case off
    case minutes(Int)
    case endOfTrack

    public static let presets: [SleepTimerOption] = [
        .off,
        .minutes(15),
        .minutes(30),
        .minutes(45),
        .minutes(60),
        .endOfTrack,
    ]

    public var id: String {
        switch self {
        case .off: "off"
        case let .minutes(m): "min_\(m)"
        case .endOfTrack: "end_of_track"
        }
    }

    public func label(for locale: Locale) -> String {
        switch self {
        case .off: DhammaLocalization.text("Off", my: "ပိတ်ထားသည်", locale: locale)
        case let .minutes(mins): DhammaLocalization.formatMinutes(mins, locale: locale)
        case .endOfTrack: DhammaLocalization.text("End of talk", my: "တရားတော်အဆုံး", locale: locale)
        }
    }

    public var label: String {
        label(for: .autoupdatingCurrent)
    }
}

public struct PlaybackSettings: Equatable, Codable, Sendable {
    public static let validRates: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    public static let validBrowseLimits: [Int] = [25, 50, 100, 200]

    public var playbackRate: Float
    public var browseLimit: Int
    public var theme: ThemePreference
    public var volume: Float
    public var muted: Bool
    public var repeatMode: RepeatMode
    public var iCloudSyncEnabled: Bool
    public var includeArchivalFormats: Bool
    public var appLanguage: AppLanguage
    public var sleepTimerFadeOutEnabled: Bool
    public var voiceClarityEnabled: Bool
    public var updatedAt: Int64

    public init(
        playbackRate: Float = 1.0,
        browseLimit: Int = 100,
        theme: ThemePreference = .system,
        volume: Float = 1.0,
        muted: Bool = false,
        repeatMode: RepeatMode = .off,
        iCloudSyncEnabled: Bool = true,
        includeArchivalFormats: Bool = false,
        appLanguage: AppLanguage = .system,
        sleepTimerFadeOutEnabled: Bool = true,
        voiceClarityEnabled: Bool = false,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.playbackRate = playbackRate
        self.browseLimit = browseLimit
        self.theme = theme
        self.volume = volume
        self.muted = muted
        self.repeatMode = repeatMode
        self.iCloudSyncEnabled = iCloudSyncEnabled
        self.includeArchivalFormats = includeArchivalFormats
        self.appLanguage = appLanguage
        self.sleepTimerFadeOutEnabled = sleepTimerFadeOutEnabled
        self.voiceClarityEnabled = voiceClarityEnabled
        self.updatedAt = updatedAt
        self.sanitize()
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.playbackRate = try container.decodeIfPresent(Float.self, forKey: .playbackRate) ?? 1.0
        self.browseLimit = try container.decodeIfPresent(Int.self, forKey: .browseLimit) ?? 100
        self.theme = try container.decodeIfPresent(ThemePreference.self, forKey: .theme) ?? .system
        self.volume = try container.decodeIfPresent(Float.self, forKey: .volume) ?? 1.0
        self.muted = try container.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        self.repeatMode = try container.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .off
        self.iCloudSyncEnabled = try container.decodeIfPresent(Bool.self, forKey: .iCloudSyncEnabled) ?? true
        self.includeArchivalFormats = try container.decodeIfPresent(Bool.self, forKey: .includeArchivalFormats) ?? false
        self.appLanguage = try container.decodeIfPresent(AppLanguage.self, forKey: .appLanguage) ?? .system
        self.sleepTimerFadeOutEnabled = try container.decodeIfPresent(Bool.self, forKey: .sleepTimerFadeOutEnabled) ?? true
        self.voiceClarityEnabled = try container.decodeIfPresent(Bool.self, forKey: .voiceClarityEnabled) ?? false
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        self.sanitize()
    }

    public mutating func sanitize() {
        if !Self.validRates.contains(where: { abs($0 - playbackRate) < 0.01 }) {
            playbackRate = 1.0
        }
        if !Self.validBrowseLimits.contains(browseLimit) {
            browseLimit = 100
        }
        if !volume.isFinite {
            volume = 1.0
        }
        volume = min(max(volume, 0.0), 1.0)
    }
}

public struct FavoriteEntry: Equatable, Hashable, Codable, Sendable {
    public let talkId: Int64
    public let addedAt: Int64

    public init(talkId: Int64, addedAt: Int64) {
        self.talkId = talkId
        self.addedAt = addedAt
    }
}

public struct HistoryEntry: Equatable, Hashable, Codable, Sendable {
    public let talkId: Int64
    public let playedAt: Int64

    public init(talkId: Int64, playedAt: Int64) {
        self.talkId = talkId
        self.playedAt = playedAt
    }
}

public struct ResumeEntry: Equatable, Hashable, Codable, Sendable {
    public let talkId: Int64
    public let position: Double
    public let duration: Double
    public let pageIndex: Int
    public let updatedAt: Int64

    public init(talkId: Int64, position: Double, duration: Double, pageIndex: Int = 0, updatedAt: Int64) {
        self.talkId = talkId
        self.position = max(0, position)
        self.duration = max(0, duration)
        self.pageIndex = max(0, pageIndex)
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.talkId = try container.decode(Int64.self, forKey: .talkId)
        self.position = max(0, try container.decode(Double.self, forKey: .position))
        self.duration = max(0, try container.decodeIfPresent(Double.self, forKey: .duration) ?? 0)
        self.pageIndex = max(0, try container.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0)
        self.updatedAt = try container.decode(Int64.self, forKey: .updatedAt)
    }

    public var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    /// True when playback reached within 5 seconds of the end or >= 98% of the total duration.
    public var isEffectivelyFinished: Bool {
        guard duration > 0 else { return false }
        return position >= max(0, duration - 5.0) || progress >= 0.98
    }
}

public struct CompletedTalkEntry: Equatable, Hashable, Codable, Sendable {
    public let talkId: Int64
    public let completedAt: Int64

    public init(talkId: Int64, completedAt: Int64 = Int64(Date().timeIntervalSince1970)) {
        self.talkId = talkId
        self.completedAt = completedAt
    }
}

public struct MeditationSession: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: String
    public let durationSeconds: Int
    public let bellIntervalSeconds: Int
    public let talkId: Int64?
    public let completedAt: Int64

    public init(
        id: String = UUID().uuidString.lowercased(),
        durationSeconds: Int,
        bellIntervalSeconds: Int = 0,
        talkId: Int64? = nil,
        completedAt: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.id = id
        self.durationSeconds = max(60, durationSeconds)
        self.bellIntervalSeconds = max(0, bellIntervalSeconds)
        self.talkId = talkId
        self.completedAt = completedAt
    }
}

public struct StudyBookmark: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: String
    public let talkId: Int64
    public let position: Double
    public let pageIndex: Int?
    public let note: String
    public let createdAt: Int64

    public init(
        id: String = UUID().uuidString.lowercased(),
        talkId: Int64,
        position: Double = 0,
        pageIndex: Int? = nil,
        note: String = "",
        createdAt: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.id = id
        self.talkId = talkId
        self.position = max(0, position)
        self.pageIndex = pageIndex.map { max(0, $0) }
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        self.createdAt = createdAt
    }
}

public struct DownloadRecord: Equatable, Hashable, Codable, Sendable {
    public let talkId: Int64
    public let fileName: String
    public let fileSize: Int64
    public let createdAt: Int64

    public init(talkId: Int64, fileName: String, fileSize: Int64, createdAt: Int64) {
        self.talkId = talkId
        self.fileName = fileName
        self.fileSize = fileSize
        self.createdAt = createdAt
    }
}

public struct UserStateSnapshot: Equatable, Sendable {
    public let favorites: [FavoriteEntry]
    public let history: [HistoryEntry]
    public let resumes: [Int64: ResumeEntry]
    public let bookmarks: [StudyBookmark]
    public let queue: [Int64]
    public let downloads: [Int64: DownloadRecord]
    public let settings: PlaybackSettings
    public let currentTalkId: Int64?
    public let completedTalkIDs: Set<Int64>
    public let meditationSessions: [MeditationSession]

    public static let empty = UserStateSnapshot(
        favorites: [],
        history: [],
        resumes: [:],
        bookmarks: [],
        queue: [],
        downloads: [:],
        settings: PlaybackSettings(),
        currentTalkId: nil,
        completedTalkIDs: [],
        meditationSessions: []
    )

    public init(
        favorites: [FavoriteEntry],
        history: [HistoryEntry],
        resumes: [Int64: ResumeEntry],
        bookmarks: [StudyBookmark] = [],
        queue: [Int64],
        downloads: [Int64: DownloadRecord],
        settings: PlaybackSettings,
        currentTalkId: Int64?,
        completedTalkIDs: Set<Int64> = [],
        meditationSessions: [MeditationSession] = []
    ) {
        self.favorites = favorites
        self.history = history
        self.resumes = resumes
        self.bookmarks = bookmarks
        self.queue = queue
        self.downloads = downloads
        self.settings = settings
        self.currentTalkId = currentTalkId
        self.completedTalkIDs = completedTalkIDs
        self.meditationSessions = meditationSessions
    }

    public var favoriteIDs: Set<Int64> {
        Set(favorites.map(\.talkId))
    }
}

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
