import Foundation
import GRDB

extension CatalogueStore {
    static let mediaSelectColumns = """
        SELECT m.id, m.title, m.title_myanmar, COALESCE(m.format, '') AS format,
               m.language, m.url, m.file_size, m.duration, m.date_recorded,
               m.location, m.teacher_id, COALESCE(t.name, '') AS teacher_name, m.type
        """

    static let allowedURLPredicate = """
        (LOWER(m.url) LIKE 'http://dhammadownload.com/%'
         OR LOWER(m.url) LIKE 'https://dhammadownload.com/%'
         OR LOWER(m.url) LIKE 'http://www.dhammadownload.com/%'
         OR LOWER(m.url) LIKE 'https://www.dhammadownload.com/%'
         OR LOWER(m.url) LIKE 'http://www.abhidhammafoundation.org/%'
         OR LOWER(m.url) LIKE 'https://www.abhidhammafoundation.org/%')
        """

    static let playableMediaPredicate = """
        (LOWER(COALESCE(m.format, '')) IN ('mp3', 'mp4', 'pdf') AND \(allowedURLPredicate))
        """

    static func detectFTS5(in queue: DatabaseQueue) -> Bool {
        (try? queue.read { db in
            try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'media_fts')"
            ) ?? false
        }) ?? false
    }

    static func escapeLikePattern(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    static func splitSearchTokens(from raw: String) -> (ascii: [String], myanmar: [String]) {
        let tokens = raw
            .split { $0.isWhitespace || $0.isPunctuation }
            .map { $0.replacingOccurrences(of: "\"", with: "") }
            .filter { !$0.isEmpty }
        var ascii: [String] = []
        var myanmar: [String] = []
        for token in tokens {
            if MyanmarText.containsMyanmarScript(token) {
                myanmar.append(token)
            } else {
                ascii.append(token)
            }
        }
        return (ascii, myanmar)
    }

    static func makeFTS5Query(from tokens: [String]) -> String? {
        let sanitized = tokens
            .map { $0.replacingOccurrences(of: "\"", with: "") }
            .filter { !$0.isEmpty }
        guard !sanitized.isEmpty else { return nil }
        return sanitized.map { "\"\($0)\"*" }.joined(separator: " AND ")
    }

    static func makeFTS5Query(from raw: String) -> String? {
        let split = splitSearchTokens(from: raw)
        guard split.myanmar.isEmpty else { return nil }
        return makeFTS5Query(from: split.ascii)
    }

    static func compareCollections(
        _ lhs: CollectionSummary,
        _ rhs: CollectionSummary,
        order: CollectionSortOrder
    ) -> Bool {
        let leftRank = lhs.teacherId.map(FeaturedTeachers.rank) ?? Int.max
        let rightRank = rhs.teacherId.map(FeaturedTeachers.rank) ?? Int.max

        switch order {
        case .featured:
            if leftRank != rightRank { return leftRank < rightRank }
            if lhs.talkCount != rhs.talkCount { return lhs.talkCount > rhs.talkCount }
            if lhs.name != rhs.name { return MyanmarText.naturalSortAscending(lhs.name, rhs.name) }
            return lhs.id < rhs.id
        case .mostTalks:
            if lhs.talkCount != rhs.talkCount { return lhs.talkCount > rhs.talkCount }
            if leftRank != rightRank { return leftRank < rightRank }
            if lhs.name != rhs.name { return MyanmarText.naturalSortAscending(lhs.name, rhs.name) }
            return lhs.id < rhs.id
        case .nameAscending:
            if lhs.name != rhs.name { return MyanmarText.naturalSortAscending(lhs.name, rhs.name) }
            if leftRank != rightRank { return leftRank < rightRank }
            return lhs.id < rhs.id
        case .teacherAscending:
            if lhs.teacherName != rhs.teacherName {
                return MyanmarText.naturalSortAscending(lhs.teacherName, rhs.teacherName)
            }
            if lhs.name != rhs.name { return MyanmarText.naturalSortAscending(lhs.name, rhs.name) }
            return lhs.id < rhs.id
        }
    }

    static func mapTeacher(_ row: Row) -> Teacher {
        let id: Int64 = row["id"]
        return Teacher(
            id: id,
            name: MyanmarText.normalizedOr(row["name"] ?? "", fallback: "Unknown Teacher"),
            nameMyanmar: MyanmarText.optionalNormalized(row["name_myanmar"]),
            talkCount: row["talk_count"],
            isFeatured: FeaturedTeachers.isFeatured(id)
        )
    }

    static func mapCollection(_ row: Row) -> CollectionSummary {
        CollectionSummary(
            id: row["id"],
            name: MyanmarText.normalizedOr(row["name"] ?? "", fallback: "Untitled Collection"),
            teacherId: row["teacher_id"],
            teacherName: MyanmarText.normalizedOr(row["teacher_name"] ?? "", fallback: "Various Teachers"),
            talkCount: row["talk_count"]
        )
    }

    static func mapTalk(_ row: Row) -> Talk {
        Talk(
            id: row["id"],
            title: MyanmarText.normalizedOr(row["title"] ?? "", fallback: "Untitled Talk"),
            titleMyanmar: MyanmarText.optionalNormalized(row["title_myanmar"]),
            format: MyanmarText.normalize(row["format"] ?? ""),
            language: MyanmarText.normalizedOr(row["language"] ?? "", fallback: "my"),
            url: (row["url"] as String? ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            fileSize: row["file_size"],
            duration: MyanmarText.optionalNormalized(row["duration"]),
            dateRecorded: MyanmarText.optionalNormalized(row["date_recorded"]),
            location: MyanmarText.optionalNormalized(row["location"]),
            teacherId: row["teacher_id"],
            teacherName: MyanmarText.normalizedOr(row["teacher_name"] ?? "", fallback: "Unknown Teacher"),
            mediaType: MyanmarText.normalize(row["type"] ?? "")
        )
    }
}
