import Foundation
import GRDB

public enum CatalogueStoreError: Error, LocalizedError, Sendable {
    case databaseNotFound
    case readOnlyViolation

    public var errorDescription: String? {
        switch self {
        case .databaseNotFound:
            "Bundled dhamma.db catalogue could not be located."
        case .readOnlyViolation:
            "The Dhamma Echo catalogue database is strictly read-only."
        }
    }
}

/// Strictly read-only GRDB reader for the bundled `dhamma.db` SQLite catalogue.
public final class CatalogueStore: Sendable {
    private let dbQueue: DatabaseQueue

    public init(databaseURL: URL) throws {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            throw CatalogueStoreError.databaseNotFound
        }
        var config = Configuration()
        config.readonly = true
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA query_only = true")
        }
        self.dbQueue = try DatabaseQueue(path: databaseURL.path, configuration: config)
    }

    /// Convenience initializer for unit tests using a pre-populated in-memory or temporary SQLite database.
    public init(databaseQueue: DatabaseQueue) throws {
        try databaseQueue.read { db in
            try db.execute(sql: "PRAGMA query_only = true")
        }
        self.dbQueue = databaseQueue
    }

    public func summary() async throws -> CatalogueSummary {
        try await dbQueue.read { db in
            let total = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM media") ?? 0
            let audio = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM media WHERE LOWER(type) = 'audio'") ?? 0
            let video = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM media WHERE LOWER(type) = 'video'") ?? 0
            let ebook = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM media WHERE LOWER(type) = 'ebook'") ?? 0
            let teachers = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM teachers") ?? 0
            let collections = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM collections") ?? 0
            return CatalogueSummary(
                totalItems: total,
                audioCount: audio,
                videoCount: video,
                ebookCount: ebook,
                teacherCount: teachers,
                collectionCount: collections
            )
        }
    }

    public func categories() async throws -> [CategoryItem] {
        try await dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT c.id, c.name, c.type, c.language, COUNT(m.id) AS media_count
                FROM categories c
                LEFT JOIN media m ON m.category_id = c.id
                GROUP BY c.id
                HAVING media_count > 0
                ORDER BY media_count DESC, c.id ASC
                """
            )
            return rows.map { row in
                CategoryItem(
                    id: row["id"],
                    name: MyanmarText.normalizedOr(row["name"] ?? "", fallback: "Uncategorized"),
                    mediaType: MyanmarText.normalize(row["type"] ?? ""),
                    language: MyanmarText.normalizedOr(row["language"] ?? "", fallback: "my"),
                    count: row["media_count"]
                )
            }
        }
    }

    public func teachers(filter: String? = nil) async throws -> [Teacher] {
        let query = filter.map(MyanmarText.normalize) ?? ""
        return try await dbQueue.read { db in
            let rows: [Row]
            if query.isEmpty {
                rows = try Row.fetchAll(
                    db,
                    sql: """
                    SELECT t.id, t.name, t.name_myanmar, COUNT(m.id) AS talk_count
                    FROM teachers t
                    LEFT JOIN media m ON m.teacher_id = t.id
                    GROUP BY t.id
                    HAVING talk_count > 0
                    """
                )
            } else {
                let pattern = "%\(query)%"
                rows = try Row.fetchAll(
                    db,
                    sql: """
                    SELECT t.id, t.name, t.name_myanmar, COUNT(m.id) AS talk_count
                    FROM teachers t
                    LEFT JOIN media m ON m.teacher_id = t.id
                    WHERE LOWER(t.name) LIKE LOWER(?) OR LOWER(COALESCE(t.name_myanmar, '')) LIKE LOWER(?)
                    GROUP BY t.id
                    HAVING talk_count > 0
                    """,
                    arguments: [pattern, pattern]
                )
            }

            var teachers = rows.map(Self.mapTeacher)
            teachers.sort { lhs, rhs in
                let leftRank = FeaturedTeachers.rank(lhs.id)
                let rightRank = FeaturedTeachers.rank(rhs.id)
                if leftRank != rightRank { return leftRank < rightRank }
                if lhs.talkCount != rhs.talkCount { return lhs.talkCount > rhs.talkCount }
                return MyanmarText.naturalSortAscending(lhs.name, rhs.name)
            }
            return teachers
        }
    }

    public func featuredTeachers() async throws -> [Teacher] {
        let all = try await teachers(filter: nil)
        return all.filter(\.isFeatured)
    }

    public func teacherDetail(id teacherId: Int64) async throws -> TeacherDetail? {
        try await dbQueue.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: """
                SELECT t.id, t.name, t.name_myanmar, t.title, t.description,
                       (SELECT COUNT(*) FROM media m WHERE m.teacher_id = t.id) AS talk_count
                FROM teachers t
                WHERE t.id = ?
                """,
                arguments: [teacherId]
            ) else {
                return nil
            }

            let collectionRows = try Row.fetchAll(
                db,
                sql: """
                SELECT c.id, c.name, c.teacher_id, COALESCE(t.name, '') AS teacher_name,
                       COUNT(mc.media_id) AS talk_count
                FROM collections c
                LEFT JOIN teachers t ON t.id = c.teacher_id
                LEFT JOIN media_collections mc ON mc.collection_id = c.id
                WHERE c.teacher_id = ?
                GROUP BY c.id
                HAVING talk_count > 0
                """,
                arguments: [teacherId]
            )
            var collections = collectionRows.map(Self.mapCollection)
            collections.sort { MyanmarText.naturalSortAscending($0.name, $1.name) }

            let talkRows = try Row.fetchAll(
                db,
                sql: """
                SELECT m.id, m.title, m.title_myanmar, COALESCE(m.format, '') AS format,
                       m.language, m.url, m.file_size, m.duration, m.date_recorded,
                       m.location, m.teacher_id, COALESCE(t.name, '') AS teacher_name, m.type
                FROM media m
                LEFT JOIN teachers t ON t.id = m.teacher_id
                WHERE m.teacher_id = ?
                ORDER BY m.id ASC
                LIMIT 200
                """,
                arguments: [teacherId]
            )
            var topTalks = talkRows.map(Self.mapTalk)
            topTalks.sort { MyanmarText.naturalSortAscending($0.title, $1.title) }

            return TeacherDetail(
                id: row["id"],
                name: MyanmarText.normalizedOr(row["name"] ?? "", fallback: "Unknown Teacher"),
                nameMyanmar: MyanmarText.optionalNormalized(row["name_myanmar"]),
                title: MyanmarText.optionalNormalized(row["title"]),
                description: MyanmarText.optionalNormalized(row["description"]),
                talkCount: row["talk_count"],
                isFeatured: FeaturedTeachers.isFeatured(teacherId),
                collections: collections,
                topTalks: topTalks
            )
        }
    }

    public func collections(
        filter: String? = nil,
        sort: CollectionSortOrder = .featured,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> [CollectionSummary] {
        try await collectionsPage(filter: filter, sort: sort, limit: limit, offset: offset).items
    }

    public func collectionsPage(
        filter: String? = nil,
        sort: CollectionSortOrder = .featured,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> CollectionPage {
        let query = filter.map(MyanmarText.normalize) ?? ""
        let clampedLimit = min(max(limit, 1), 500)
        let clampedOffset = max(offset, 0)

        return try await dbQueue.read { db in
            let rows: [Row]
            if query.isEmpty {
                rows = try Row.fetchAll(
                    db,
                    sql: """
                    SELECT c.id, c.name, c.teacher_id, COALESCE(t.name, '') AS teacher_name,
                           COUNT(mc.media_id) AS talk_count
                    FROM collections c
                    LEFT JOIN teachers t ON t.id = c.teacher_id
                    LEFT JOIN media_collections mc ON mc.collection_id = c.id
                    GROUP BY c.id
                    HAVING talk_count > 0
                    """
                )
            } else {
                let pattern = "%\(query)%"
                rows = try Row.fetchAll(
                    db,
                    sql: """
                    SELECT c.id, c.name, c.teacher_id, COALESCE(t.name, '') AS teacher_name,
                           COUNT(mc.media_id) AS talk_count
                    FROM collections c
                    LEFT JOIN teachers t ON t.id = c.teacher_id
                    LEFT JOIN media_collections mc ON mc.collection_id = c.id
                    WHERE LOWER(c.name) LIKE LOWER(?) OR LOWER(COALESCE(t.name, '')) LIKE LOWER(?)
                    GROUP BY c.id
                    HAVING talk_count > 0
                    """,
                    arguments: [pattern, pattern]
                )
            }

            var mapped = rows.map(Self.mapCollection)
            mapped.sort { Self.compareCollections($0, $1, order: sort) }

            let total = mapped.count
            guard clampedOffset < total else {
                return CollectionPage(items: [], total: total)
            }
            let end = min(clampedOffset + clampedLimit, total)
            return CollectionPage(items: Array(mapped[clampedOffset..<end]), total: total)
        }
    }

    private static func compareCollections(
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

    public func collectionDetail(id collectionId: Int64) async throws -> CollectionDetail? {
        try await dbQueue.read { db in
            guard let header = try Row.fetchOne(
                db,
                sql: """
                SELECT c.id, c.name, c.description, c.teacher_id, COALESCE(t.name, '') AS teacher_name
                FROM collections c
                LEFT JOIN teachers t ON t.id = c.teacher_id
                WHERE c.id = ?
                """,
                arguments: [collectionId]
            ) else {
                return nil
            }

            let trackRows = try Row.fetchAll(
                db,
                sql: """
                SELECT m.id, m.title, m.title_myanmar, COALESCE(m.format, '') AS format,
                       m.language, m.url, m.file_size, m.duration, m.date_recorded,
                       m.location, m.teacher_id, COALESCE(t.name, '') AS teacher_name, m.type,
                       COALESCE(mc.track_number, 0) AS track_number
                FROM media_collections mc
                INNER JOIN media m ON m.id = mc.media_id
                LEFT JOIN teachers t ON t.id = m.teacher_id
                WHERE mc.collection_id = ?
                ORDER BY mc.track_number ASC, m.id ASC
                """,
                arguments: [collectionId]
            )

            var pairs: [(Int, Talk)] = trackRows.map { row in
                (row["track_number"] ?? 0, Self.mapTalk(row))
            }
            if pairs.contains(where: { $0.0 > 0 }) {
                pairs.sort { lhs, rhs in
                    if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
                    return MyanmarText.naturalSortAscending(lhs.1.title, rhs.1.title)
                }
            } else {
                pairs.sort { MyanmarText.naturalSortAscending($0.1.title, $1.1.title) }
            }

            let tracks = pairs.map(\.1)
            return CollectionDetail(
                id: header["id"],
                name: MyanmarText.normalizedOr(header["name"] ?? "", fallback: "Untitled Collection"),
                description: MyanmarText.optionalNormalized(header["description"]),
                teacherId: header["teacher_id"],
                teacherName: MyanmarText.normalizedOr(header["teacher_name"] ?? "", fallback: "Various Teachers"),
                talkCount: tracks.count,
                tracks: tracks
            )
        }
    }

    public func searchMedia(_ query: SearchQuery) async throws -> SearchPage {
        try await dbQueue.read { db in
            var clauses: [String] = []
            var values: [DatabaseValueConvertible] = []

            if let kindValue = query.kind.databaseFilterValue {
                clauses.append("LOWER(m.type) = ?")
                values.append(kindValue)
            }

            if query.playableOnly {
                clauses.append("LOWER(COALESCE(m.format, '')) IN ('mp3', 'mp4', 'pdf')")
            }

            if let rawLang = query.language?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawLang.isEmpty {
                let normalizedLang: String
                switch rawLang.lowercased() {
                case "en", "en-us", "english": normalizedLang = "english"
                case "my", "my-mm", "myanmar": normalizedLang = "myanmar"
                default: normalizedLang = rawLang.lowercased()
                }
                clauses.append("LOWER(m.language) = LOWER(?)")
                values.append(normalizedLang)
            }

            if let teacherId = query.teacherId {
                clauses.append("m.teacher_id = ?")
                values.append(teacherId)
            }

            if let categoryId = query.categoryId {
                clauses.append("m.category_id = ?")
                values.append(categoryId)
            }

            let cleanedText = MyanmarText.normalize(query.text)
            if !cleanedText.isEmpty {
                let pattern = "%\(cleanedText)%"
                let clause = "(LOWER(m.title) LIKE LOWER(?) "
                    + "OR LOWER(COALESCE(m.title_myanmar, '')) LIKE LOWER(?) "
                    + "OR LOWER(COALESCE(t.name, '')) LIKE LOWER(?))"
                clauses.append(clause)
                values.append(pattern)
                values.append(pattern)
                values.append(pattern)
            }

            let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
            let countSQL = "SELECT COUNT(*) FROM media m LEFT JOIN teachers t ON t.id = m.teacher_id \(whereClause)"
            let total = try Int.fetchOne(db, sql: countSQL, arguments: StatementArguments(values)) ?? 0

            let limit = query.limit <= 0 ? 100 : min(query.limit, 500)
            let offset = max(query.offset, 0)
            var listValues = values
            listValues.append(limit)
            listValues.append(offset)

            let listSQL = """
            SELECT m.id, m.title, m.title_myanmar, COALESCE(m.format, '') AS format,
                   m.language, m.url, m.file_size, m.duration, m.date_recorded,
                   m.location, m.teacher_id, COALESCE(t.name, '') AS teacher_name, m.type
            FROM media m
            LEFT JOIN teachers t ON t.id = m.teacher_id
            \(whereClause)
            ORDER BY m.id ASC
            LIMIT ? OFFSET ?
            """
            let rows = try Row.fetchAll(db, sql: listSQL, arguments: StatementArguments(listValues))
            return SearchPage(items: rows.map(Self.mapTalk), total: total)
        }
    }

    public func talk(id talkId: Int64) async throws -> Talk? {
        try await dbQueue.read { db in
            let row = try Row.fetchOne(
                db,
                sql: """
                SELECT m.id, m.title, m.title_myanmar, COALESCE(m.format, '') AS format,
                       m.language, m.url, m.file_size, m.duration, m.date_recorded,
                       m.location, m.teacher_id, COALESCE(t.name, '') AS teacher_name, m.type
                FROM media m
                LEFT JOIN teachers t ON t.id = m.teacher_id
                WHERE m.id = ?
                """,
                arguments: [talkId]
            )
            return row.map(Self.mapTalk)
        }
    }

    public func talks(ids: [Int64]) async throws -> [Talk] {
        guard !ids.isEmpty else { return [] }
        return try await dbQueue.read { db in
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
            let sql = """
            SELECT m.id, m.title, m.title_myanmar, COALESCE(m.format, '') AS format,
                   m.language, m.url, m.file_size, m.duration, m.date_recorded,
                   m.location, m.teacher_id, COALESCE(t.name, '') AS teacher_name, m.type
            FROM media m
            LEFT JOIN teachers t ON t.id = m.teacher_id
            WHERE m.id IN (\(placeholders))
            """
            let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(ids))
            var byId: [Int64: Talk] = [:]
            byId.reserveCapacity(rows.count)
            for row in rows {
                let talk = Self.mapTalk(row)
                byId[talk.id] = talk
            }
            return ids.compactMap { byId[$0] }
        }
    }

    public func quickSearch(_ rawQuery: String, perGroup: Int = 6) async throws -> QuickSearchResults {
        let cleaned = MyanmarText.normalize(rawQuery)
        let limit = min(max(perGroup, 1), 20)

        if cleaned.isEmpty {
            let featured = Array((try await featuredTeachers()).prefix(limit))
            let topCollections = try await collections(filter: nil, limit: limit, offset: 0)
            return QuickSearchResults(teachers: featured, collections: topCollections, talks: [])
        }

        async let teacherMatches = teachers(filter: cleaned)
        async let collectionMatches = collections(filter: cleaned, limit: limit, offset: 0)
        async let talkMatches = searchMedia(SearchQuery(text: cleaned, limit: limit))

        return QuickSearchResults(
            teachers: Array((try await teacherMatches).prefix(limit)),
            collections: try await collectionMatches,
            talks: try await talkMatches.items
        )
    }

    private static func mapTeacher(_ row: Row) -> Teacher {
        let id: Int64 = row["id"]
        return Teacher(
            id: id,
            name: MyanmarText.normalizedOr(row["name"] ?? "", fallback: "Unknown Teacher"),
            nameMyanmar: MyanmarText.optionalNormalized(row["name_myanmar"]),
            talkCount: row["talk_count"],
            isFeatured: FeaturedTeachers.isFeatured(id)
        )
    }

    private static func mapCollection(_ row: Row) -> CollectionSummary {
        CollectionSummary(
            id: row["id"],
            name: MyanmarText.normalizedOr(row["name"] ?? "", fallback: "Untitled Collection"),
            teacherId: row["teacher_id"],
            teacherName: MyanmarText.normalizedOr(row["teacher_name"] ?? "", fallback: "Various Teachers"),
            talkCount: row["talk_count"]
        )
    }

    private static func mapTalk(_ row: Row) -> Talk {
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
