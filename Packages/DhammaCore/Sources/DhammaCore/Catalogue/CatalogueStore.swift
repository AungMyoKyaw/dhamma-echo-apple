import Foundation
import GRDB
import os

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
/// Uses canonical lowercase index predicates, in-memory collection caching, and FTS5 ranked search when present.
public final class CatalogueStore: Sendable {
    private let dbQueue: DatabaseQueue
    private let hasFTS5: Bool
    private let cachedCollections = OSAllocatedUnfairLock<[Bool: [CollectionSummary]]>(initialState: [:])

    public init(databaseURL: URL) throws {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            throw CatalogueStoreError.databaseNotFound
        }
        var config = Configuration()
        config.readonly = true
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA query_only = true")
        }
        let queue = try DatabaseQueue(path: databaseURL.path, configuration: config)
        self.dbQueue = queue
        self.hasFTS5 = Self.detectFTS5(in: queue)
    }

    /// Convenience initializer for unit tests using a pre-populated in-memory or temporary SQLite database.
    public init(databaseQueue: DatabaseQueue) throws {
        try databaseQueue.read { db in
            try db.execute(sql: "PRAGMA query_only = true")
        }
        self.dbQueue = databaseQueue
        self.hasFTS5 = Self.detectFTS5(in: databaseQueue)
    }

    public func summary() async throws -> CatalogueSummary {
        let allowedSQL = Self.allowedURLPredicate
        return try await dbQueue.read { db in
            let total = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM media") ?? 0
            let audio = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM media WHERE type = 'audio'") ?? 0
            let video = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM media WHERE type = 'video'") ?? 0
            let ebook = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM media WHERE type = 'ebook'") ?? 0
            let playableAudio = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM media m WHERE m.type = 'audio' AND LOWER(COALESCE(m.format, '')) = 'mp3' AND \(allowedSQL)"
            ) ?? 0
            let playableVideo = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM media m WHERE m.type = 'video' AND LOWER(COALESCE(m.format, '')) = 'mp4' AND \(allowedSQL)"
            ) ?? 0
            let playableEbook = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM media m WHERE m.type = 'ebook' AND LOWER(COALESCE(m.format, '')) = 'pdf' AND \(allowedSQL)"
            ) ?? 0
            let playablePredicate = Self.playableMediaPredicate
            let teachers = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM teachers") ?? 0
            let playableTeachers = try Int.fetchOne(
                db,
                sql: """
                SELECT COUNT(DISTINCT m.teacher_id)
                FROM media m
                WHERE m.teacher_id IS NOT NULL AND \(playablePredicate)
                """
            ) ?? 0
            let collections = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM collections") ?? 0
            let playableCollections = try Int.fetchOne(
                db,
                sql: """
                SELECT COUNT(DISTINCT mc.collection_id)
                FROM media_collections mc
                INNER JOIN media m ON m.id = mc.media_id
                WHERE \(playablePredicate)
                """
            ) ?? 0
            return CatalogueSummary(
                totalItems: total,
                audioCount: audio,
                videoCount: video,
                ebookCount: ebook,
                playableAudioCount: playableAudio,
                playableVideoCount: playableVideo,
                playableEbookCount: playableEbook,
                teacherCount: teachers,
                playableTeacherCount: playableTeachers,
                collectionCount: collections,
                playableCollectionCount: playableCollections
            )
        }
    }

    public func categories(playableOnly: Bool = false) async throws -> [CategoryItem] {
        let joinCondition = playableOnly
            ? "m.category_id = c.id AND \(Self.playableMediaPredicate)"
            : "m.category_id = c.id"
        return try await dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT c.id, c.name, c.type, c.language, COUNT(m.id) AS media_count
                FROM categories c
                LEFT JOIN media m ON \(joinCondition)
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

    public func teachers(filter: String? = nil, playableOnly: Bool = false) async throws -> [Teacher] {
        let query = filter.map(MyanmarText.normalize) ?? ""
        let joinCondition = playableOnly
            ? "m.teacher_id = t.id AND \(Self.playableMediaPredicate)"
            : "m.teacher_id = t.id"
        return try await dbQueue.read { db in
            let rows: [Row]
            if query.isEmpty {
                rows = try Row.fetchAll(
                    db,
                    sql: """
                    SELECT t.id, t.name, t.name_myanmar, COUNT(m.id) AS talk_count
                    FROM teachers t
                    LEFT JOIN media m ON \(joinCondition)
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
                    LEFT JOIN media m ON \(joinCondition)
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

    public func featuredTeachers(playableOnly: Bool = false) async throws -> [Teacher] {
        let all = try await teachers(filter: nil, playableOnly: playableOnly)
        return all.filter(\.isFeatured)
    }

    public func teacherDetail(id teacherId: Int64, playableOnly: Bool = false) async throws -> TeacherDetail? {
        let countPredicate = playableOnly ? " AND \(Self.playableMediaPredicate)" : ""
        return try await dbQueue.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: """
                SELECT t.id, t.name, t.name_myanmar, t.title, t.description,
                       (SELECT COUNT(*) FROM media m WHERE m.teacher_id = t.id\(countPredicate)) AS talk_count
                FROM teachers t
                WHERE t.id = ?
                """,
                arguments: [teacherId]
            ) else {
                return nil
            }

            let collectionJoin = playableOnly
                ? "LEFT JOIN media m ON m.id = mc.media_id AND \(Self.playableMediaPredicate)"
                : "LEFT JOIN media m ON m.id = mc.media_id"
            let collectionRows = try Row.fetchAll(
                db,
                sql: """
                SELECT c.id, c.name, c.teacher_id, COALESCE(t.name, '') AS teacher_name,
                       COUNT(m.id) AS talk_count
                FROM collections c
                LEFT JOIN teachers t ON t.id = c.teacher_id
                LEFT JOIN media_collections mc ON mc.collection_id = c.id
                \(collectionJoin)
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
                \(Self.mediaSelectColumns)
                FROM media m
                LEFT JOIN teachers t ON t.id = m.teacher_id
                WHERE m.teacher_id = ?\(countPredicate)
                ORDER BY m.id ASC
                LIMIT 100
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
        playableOnly: Bool = false,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> [CollectionSummary] {
        try await collectionsPage(
            filter: filter,
            sort: sort,
            playableOnly: playableOnly,
            limit: limit,
            offset: offset
        ).items
    }

    public func collectionsPage(
        filter: String? = nil,
        sort: CollectionSortOrder = .featured,
        playableOnly: Bool = false,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> CollectionPage {
        let query = filter.map(MyanmarText.normalize) ?? ""
        let clampedLimit = min(max(limit, 1), 500)
        let clampedOffset = max(offset, 0)

        let allCollections = try await loadAllCollectionsCached(playableOnly: playableOnly)
        var filtered: [CollectionSummary]
        if query.isEmpty {
            filtered = allCollections
        } else {
            let needle = query.lowercased()
            filtered = allCollections.filter {
                $0.name.lowercased().contains(needle) || $0.teacherName.lowercased().contains(needle)
            }
        }

        if sort != .featured {
            filtered.sort { Self.compareCollections($0, $1, order: sort) }
        }

        let total = filtered.count
        guard clampedOffset < total else {
            return CollectionPage(items: [], total: total)
        }
        let end = min(clampedOffset + clampedLimit, total)
        return CollectionPage(items: Array(filtered[clampedOffset..<end]), total: total)
    }

    private func loadAllCollectionsCached(playableOnly: Bool) async throws -> [CollectionSummary] {
        if let existing = cachedCollections.withLock({ $0[playableOnly] }) {
            return existing
        }
        let mediaJoin = playableOnly
            ? "INNER JOIN media m ON m.id = mc.media_id AND \(Self.playableMediaPredicate)"
            : "INNER JOIN media m ON m.id = mc.media_id"
        let loaded = try await dbQueue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT c.id, c.name, c.teacher_id, COALESCE(t.name, '') AS teacher_name,
                       COUNT(m.id) AS talk_count
                FROM collections c
                LEFT JOIN teachers t ON t.id = c.teacher_id
                LEFT JOIN media_collections mc ON mc.collection_id = c.id
                \(mediaJoin)
                GROUP BY c.id
                HAVING talk_count > 0
                """
            )
            var mapped = rows.map(Self.mapCollection)
            mapped.sort { Self.compareCollections($0, $1, order: .featured) }
            return mapped
        }
        cachedCollections.withLock { state in
            if state[playableOnly] == nil { state[playableOnly] = loaded }
        }
        return loaded
    }

    public func collectionDetail(id collectionId: Int64, playableOnly: Bool = false) async throws -> CollectionDetail? {
        let extraFilter = playableOnly ? " AND \(Self.playableMediaPredicate)" : ""
        return try await dbQueue.read { db in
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
                \(Self.mediaSelectColumns),
                       COALESCE(mc.track_number, 0) AS track_number
                FROM media_collections mc
                INNER JOIN media m ON m.id = mc.media_id
                LEFT JOIN teachers t ON t.id = m.teacher_id
                WHERE mc.collection_id = ?\(extraFilter)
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
        let useFTS = hasFTS5
        return try await dbQueue.read { db in
            var clauses: [String] = []
            var values: [DatabaseValueConvertible] = []

            if let kindValue = query.kind.databaseFilterValue {
                clauses.append("m.type = ?")
                values.append(kindValue)
            }

            if query.playableOnly {
                clauses.append("LOWER(COALESCE(m.format, '')) IN ('mp3', 'mp4', 'pdf')")
                clauses.append(Self.allowedURLPredicate)
            }

            if let rawLang = query.language?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawLang.isEmpty {
                let normalizedLang: String
                switch rawLang.lowercased() {
                case "en", "en-us", "english": normalizedLang = "english"
                case "my", "my-mm", "myanmar": normalizedLang = "myanmar"
                default: normalizedLang = rawLang.lowercased()
                }
                clauses.append("m.language = ?")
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
            let tokenSplit = Self.splitSearchTokens(from: cleanedText)
            let ftsQuery = useFTS ? Self.makeFTS5Query(from: tokenSplit.ascii) : nil
            let ftsJoin = ftsQuery != nil ? "INNER JOIN media_fts ON media_fts.rowid = m.id" : ""

            if let ftsQuery {
                clauses.append("media_fts MATCH ?")
                values.append(ftsQuery)
            } else if !tokenSplit.ascii.isEmpty {
                for token in tokenSplit.ascii {
                    let pattern = "%\(Self.escapeLikePattern(token))%"
                    clauses.append(
                        "(LOWER(m.title) LIKE LOWER(?) ESCAPE '\\' "
                            + "OR LOWER(COALESCE(m.title_myanmar, '')) LIKE LOWER(?) ESCAPE '\\' "
                            + "OR LOWER(COALESCE(t.name, '')) LIKE LOWER(?) ESCAPE '\\')"
                    )
                    values.append(pattern)
                    values.append(pattern)
                    values.append(pattern)
                }
            }

            // Myanmar script is unspaced and combines vowels/virama, so exact substring LIKE avoids
            // FTS5 tokenization misses and diacritic-stripping false positives.
            for token in tokenSplit.myanmar {
                let pattern = "%\(Self.escapeLikePattern(token))%"
                clauses.append(
                    "(m.title LIKE ? ESCAPE '\\' "
                        + "OR COALESCE(m.title_myanmar, '') LIKE ? ESCAPE '\\' "
                        + "OR COALESCE(t.name, '') LIKE ? ESCAPE '\\')"
                )
                values.append(pattern)
                values.append(pattern)
                values.append(pattern)
            }

            let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
            let countSQL = "SELECT COUNT(*) FROM media m LEFT JOIN teachers t ON t.id = m.teacher_id \(ftsJoin) \(whereClause)"
            let total = try Int.fetchOne(db, sql: countSQL, arguments: StatementArguments(values)) ?? 0

            let limit = query.limit <= 0 ? 100 : min(query.limit, 500)
            let offset = max(query.offset, 0)
            var listValues = values
            listValues.append(limit)
            listValues.append(offset)

            let orderBy = ftsQuery != nil ? "bm25(media_fts), m.id ASC" : "m.id ASC"
            let listSQL = """
            \(Self.mediaSelectColumns)
            FROM media m
            LEFT JOIN teachers t ON t.id = m.teacher_id
            \(ftsJoin)
            \(whereClause)
            ORDER BY \(orderBy)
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
                \(Self.mediaSelectColumns)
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
            \(Self.mediaSelectColumns)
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

    public func quickSearch(_ rawQuery: String, playableOnly: Bool = false, perGroup: Int = 6) async throws -> QuickSearchResults {
        let cleaned = MyanmarText.normalize(rawQuery)
        let limit = min(max(perGroup, 1), 20)

        if cleaned.isEmpty {
            let featured = Array((try await featuredTeachers(playableOnly: playableOnly)).prefix(limit))
            let topCollections = try await collections(
                filter: nil,
                playableOnly: playableOnly,
                limit: limit,
                offset: 0
            )
            return QuickSearchResults(teachers: featured, collections: topCollections, talks: [])
        }

        async let teacherMatches = teachers(filter: cleaned, playableOnly: playableOnly)
        async let collectionMatches = collections(
            filter: cleaned,
            playableOnly: playableOnly,
            limit: limit,
            offset: 0
        )
        async let talkMatches = searchMedia(SearchQuery(text: cleaned, playableOnly: playableOnly, limit: limit))

        return QuickSearchResults(
            teachers: Array((try await teacherMatches).prefix(limit)),
            collections: try await collectionMatches,
            talks: try await talkMatches.items
        )
    }
}
