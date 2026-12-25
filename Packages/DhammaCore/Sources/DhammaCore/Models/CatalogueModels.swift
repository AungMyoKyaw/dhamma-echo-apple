import Foundation

public enum FeaturedTeachers {
    public static let orderedIDs: [Int64] = [16, 42, 40, 53, 61, 8, 55, 1307, 43]

    public static func isFeatured(_ id: Int64) -> Bool {
        orderedIDs.contains(id)
    }

    public static func rank(_ id: Int64) -> Int {
        orderedIDs.firstIndex(of: id) ?? Int.max
    }
}

public enum MediaKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case all
    case audio
    case video
    case ebook

    public var id: String { rawValue }

    public init(databaseValue: String) {
        switch databaseValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "audio":
            self = .audio
        case "video":
            self = .video
        case "ebook":
            self = .ebook
        default:
            self = .all
        }
    }

    public var databaseFilterValue: String? {
        switch self {
        case .all: nil
        case .audio: "audio"
        case .video: "video"
        case .ebook: "ebook"
        }
    }

    public func label(for locale: Locale) -> String {
        switch self {
        case .all: DhammaLocalization.text("All", my: "အားလုံး", locale: locale)
        case .audio: DhammaLocalization.text("Audio", my: "အသံတရား", locale: locale)
        case .video: DhammaLocalization.text("Video", my: "ဗီဒီယို", locale: locale)
        case .ebook: DhammaLocalization.text("eBooks", my: "စာအုပ်များ", locale: locale)
        }
    }

    public var label: String {
        label(for: .autoupdatingCurrent)
    }
}

public struct Talk: Identifiable, Hashable, Codable, Sendable {
    public let id: Int64
    public let title: String
    public let titleMyanmar: String?
    public let format: String
    public let language: String
    public let url: String
    public let fileSize: Int64?
    public let duration: String?
    public let dateRecorded: String?
    public let location: String?
    public let teacherId: Int64?
    public let teacherName: String
    public let mediaType: String

    public init(
        id: Int64,
        title: String,
        titleMyanmar: String? = nil,
        format: String,
        language: String,
        url: String,
        fileSize: Int64? = nil,
        duration: String? = nil,
        dateRecorded: String? = nil,
        location: String? = nil,
        teacherId: Int64? = nil,
        teacherName: String,
        mediaType: String
    ) {
        self.id = id
        self.title = title
        self.titleMyanmar = titleMyanmar
        self.format = format
        self.language = language
        self.url = url
        self.fileSize = fileSize
        self.duration = duration
        self.dateRecorded = dateRecorded
        self.location = location
        self.teacherId = teacherId
        self.teacherName = teacherName
        self.mediaType = mediaType
    }

    public var kind: MediaKind {
        MediaKind(databaseValue: mediaType)
    }

    public var formatLowercased: String {
        format.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var formatBadge: String {
        let lower = formatLowercased
        return lower.isEmpty ? mediaType.uppercased() : lower.uppercased()
    }

    public var isAudio: Bool { kind == .audio }
    public var isVideo: Bool { kind == .video }
    public var isEbook: Bool { kind == .ebook }

    public var isPlayableNatively: Bool {
        (formatLowercased == "mp3" || formatLowercased == "mp4") && validatedHTTPSURL != nil
    }

    public var isAudioPlayableNatively: Bool {
        formatLowercased == "mp3" && validatedHTTPSURL != nil
    }

    public var isDownloadable: Bool {
        (formatLowercased == "mp3" || formatLowercased == "pdf") && validatedHTTPSURL != nil
    }

    public var validatedHTTPSURL: URL? {
        MediaURLResolver.validatedHTTPSURL(from: url)
    }

    public var mediaURLCandidates: [URL] {
        MediaURLResolver.candidates(from: url)
    }

    public var downloadURLCandidates: [URL] {
        guard isDownloadable else { return [] }
        return mediaURLCandidates
    }

    public var displayTitle: String {
        titleMyanmar ?? title
    }
}

public struct Teacher: Identifiable, Hashable, Codable, Sendable {
    public let id: Int64
    public let name: String
    public let nameMyanmar: String?
    public let talkCount: Int
    public let isFeatured: Bool

    public init(id: Int64, name: String, nameMyanmar: String? = nil, talkCount: Int, isFeatured: Bool) {
        self.id = id
        self.name = name
        self.nameMyanmar = nameMyanmar
        self.talkCount = talkCount
        self.isFeatured = isFeatured
    }
}

public struct TeacherDetail: Identifiable, Hashable, Sendable {
    public let id: Int64
    public let name: String
    public let nameMyanmar: String?
    public let title: String?
    public let description: String?
    public let talkCount: Int
    public let isFeatured: Bool
    public let collections: [CollectionSummary]
    public let topTalks: [Talk]

    public init(
        id: Int64,
        name: String,
        nameMyanmar: String? = nil,
        title: String? = nil,
        description: String? = nil,
        talkCount: Int,
        isFeatured: Bool,
        collections: [CollectionSummary],
        topTalks: [Talk]
    ) {
        self.id = id
        self.name = name
        self.nameMyanmar = nameMyanmar
        self.title = title
        self.description = description
        self.talkCount = talkCount
        self.isFeatured = isFeatured
        self.collections = collections
        self.topTalks = topTalks
    }
}

public enum CollectionSortOrder: String, CaseIterable, Codable, Sendable, Identifiable {
    case featured
    case mostTalks
    case nameAscending
    case teacherAscending

    public var id: String { rawValue }

    public func label(for locale: Locale) -> String {
        switch self {
        case .featured: DhammaLocalization.text("Featured First", my: "အထူးရွေးချယ်မှုများ", locale: locale)
        case .mostTalks: DhammaLocalization.text("Most Talks", my: "တရားတော်အများဆုံး", locale: locale)
        case .nameAscending: DhammaLocalization.text("Title (A–Z)", my: "ခေါင်းစဉ် (က–အ)", locale: locale)
        case .teacherAscending: DhammaLocalization.text("Teacher (A–Z)", my: "ဆရာတော် (က–အ)", locale: locale)
        }
    }

    public var label: String {
        label(for: .autoupdatingCurrent)
    }
}

public struct CollectionSummary: Identifiable, Hashable, Codable, Sendable {
    public let id: Int64
    public let name: String
    public let teacherId: Int64?
    public let teacherName: String
    public let talkCount: Int

    public init(id: Int64, name: String, teacherId: Int64?, teacherName: String, talkCount: Int) {
        self.id = id
        self.name = name
        self.teacherId = teacherId
        self.teacherName = teacherName
        self.talkCount = talkCount
    }

    public var isFeaturedTeacher: Bool {
        teacherId.map(FeaturedTeachers.isFeatured) ?? false
    }
}

public struct CollectionPage: Equatable, Sendable {
    public let items: [CollectionSummary]
    public let total: Int

    public init(items: [CollectionSummary], total: Int) {
        self.items = items
        self.total = total
    }

    public static let empty = CollectionPage(items: [], total: 0)
}

public struct CollectionDetail: Identifiable, Hashable, Sendable {
    public let id: Int64
    public let name: String
    public let description: String?
    public let teacherId: Int64?
    public let teacherName: String
    public let talkCount: Int
    public let tracks: [Talk]

    public init(
        id: Int64,
        name: String,
        description: String?,
        teacherId: Int64?,
        teacherName: String,
        talkCount: Int,
        tracks: [Talk]
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.teacherId = teacherId
        self.teacherName = teacherName
        self.talkCount = talkCount
        self.tracks = tracks
    }
}

public struct CategoryItem: Identifiable, Hashable, Codable, Sendable {
    public let id: Int64
    public let name: String
    public let mediaType: String
    public let language: String
    public let count: Int

    public init(id: Int64, name: String, mediaType: String, language: String, count: Int) {
        self.id = id
        self.name = name
        self.mediaType = mediaType
        self.language = language
        self.count = count
    }
}

public struct CatalogueSummary: Equatable, Sendable {
    public let totalItems: Int
    public let audioCount: Int
    public let videoCount: Int
    public let ebookCount: Int
    public let playableAudioCount: Int
    public let playableVideoCount: Int
    public let playableEbookCount: Int
    public let teacherCount: Int
    public let playableTeacherCount: Int
    public let collectionCount: Int
    public let playableCollectionCount: Int

    public static let empty = CatalogueSummary(
        totalItems: 0,
        audioCount: 0,
        videoCount: 0,
        ebookCount: 0,
        playableAudioCount: 0,
        playableVideoCount: 0,
        playableEbookCount: 0,
        teacherCount: 0,
        playableTeacherCount: 0,
        collectionCount: 0,
        playableCollectionCount: 0
    )

    public init(
        totalItems: Int,
        audioCount: Int,
        videoCount: Int,
        ebookCount: Int,
        playableAudioCount: Int? = nil,
        playableVideoCount: Int? = nil,
        playableEbookCount: Int? = nil,
        teacherCount: Int,
        playableTeacherCount: Int? = nil,
        collectionCount: Int,
        playableCollectionCount: Int? = nil
    ) {
        self.totalItems = totalItems
        self.audioCount = audioCount
        self.videoCount = videoCount
        self.ebookCount = ebookCount
        self.playableAudioCount = playableAudioCount ?? audioCount
        self.playableVideoCount = playableVideoCount ?? videoCount
        self.playableEbookCount = playableEbookCount ?? ebookCount
        self.teacherCount = teacherCount
        self.playableTeacherCount = playableTeacherCount ?? teacherCount
        self.collectionCount = collectionCount
        self.playableCollectionCount = playableCollectionCount ?? collectionCount
    }
}

public struct SearchQuery: Equatable, Sendable {
    public var text: String
    public var kind: MediaKind
    public var language: String?
    public var teacherId: Int64?
    public var categoryId: Int64?
    public var playableOnly: Bool
    public var limit: Int
    public var offset: Int

    public init(
        text: String = "",
        kind: MediaKind = .all,
        language: String? = nil,
        teacherId: Int64? = nil,
        categoryId: Int64? = nil,
        playableOnly: Bool = false,
        limit: Int = 100,
        offset: Int = 0
    ) {
        self.text = text
        self.kind = kind
        self.language = language
        self.teacherId = teacherId
        self.categoryId = categoryId
        self.playableOnly = playableOnly
        self.limit = limit
        self.offset = offset
    }
}

public struct SearchPage: Equatable, Sendable {
    public let items: [Talk]
    public let total: Int

    public static let empty = SearchPage(items: [], total: 0)

    public init(items: [Talk], total: Int) {
        self.items = items
        self.total = total
    }
}

public struct QuickSearchResults: Equatable, Sendable {
    public let teachers: [Teacher]
    public let collections: [CollectionSummary]
    public let talks: [Talk]

    public static let empty = QuickSearchResults(teachers: [], collections: [], talks: [])

    public init(teachers: [Teacher], collections: [CollectionSummary], talks: [Talk]) {
        self.teachers = teachers
        self.collections = collections
        self.talks = talks
    }
}
