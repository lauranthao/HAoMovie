import Foundation

/// Decodable models for the HAo Movie TMDB Worker (`worker-tmdb/API.md`).
/// Field names follow the Worker's camelCase JSON exactly; `genreIDs` keeps its
/// capital `IDS`, so every type below spells out its `CodingKeys` instead of
/// relying on a key-decoding strategy. All URLs arrive as TMDB CDN strings;
/// a missing or null value decodes to nil, never to a placeholder.

public enum TMDBMediaType: String, Codable, Sendable, Hashable {
    case movie
    case tv
}

public struct TMDBCard: Codable, Sendable, Hashable, Identifiable {
    public let mediaType: TMDBMediaType
    public let id: Int
    public let name: String
    public let originalName: String
    public let year: Int?
    public let poster: URL?
    public let backdrop: URL?
    public let overview: String
    public let rating: Double?
    public let genreIDs: [Int]?
    /// Only `/v1/search` adds this: how many source videos link to the title.
    public let sources: Int?

    enum CodingKeys: String, CodingKey {
        case mediaType, id, name, originalName, year, poster, backdrop, overview, rating, genreIDs, sources
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mediaType = try container.decode(TMDBMediaType.self, forKey: .mediaType)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        originalName = try container.decodeIfPresent(String.self, forKey: .originalName) ?? ""
        year = try container.decodeIfPresent(Int.self, forKey: .year)
        poster = try container.decodeIfPresent(URL.self, forKey: .poster)
        backdrop = try container.decodeIfPresent(URL.self, forKey: .backdrop)
        overview = try container.decodeIfPresent(String.self, forKey: .overview) ?? ""
        rating = try container.decodeIfPresent(Double.self, forKey: .rating)
        genreIDs = try container.decodeIfPresent([Int].self, forKey: .genreIDs)
        sources = try container.decodeIfPresent(Int.self, forKey: .sources)
    }
}

public struct TMDBGenreItem: Codable, Sendable, Hashable {
    public let id: Int
    public let name: String
}

public struct TMDBTrailer: Codable, Sendable, Hashable {
    public let site: String
    public let key: String

    /// Where the trailer opens: YouTube watch page, or the IMDb title page.
    public var url: URL? {
        switch site {
        case "YouTube": URL(string: "https://www.youtube.com/watch?v=\(key)")
        case "IMDb": URL(string: "https://www.imdb.com/title/\(key)/")
        default: nil
        }
    }
}

public struct TMDBStudio: Codable, Sendable, Hashable {
    public let id: Int?
    public let kind: String
    public let name: String
    public let logo: URL?
}

public struct TMDBPersonCredit: Codable, Sendable, Hashable {
    public let id: Int?
    public let name: String
    public let role: String?
    public let profile: URL?

    /// Stable list identity: `id` is null for some crew entries, so the name joins it.
    public var identifiableID: String { "\(id ?? -1)-\(name)" }
}

public struct TMDBSeasonSummary: Codable, Sendable, Hashable, Identifiable {
    public let number: Int
    public let name: String
    public let episodeCount: Int
    public let year: Int?
    public let poster: URL?
    public var id: Int { number }
}

public struct TMDBEpisode: Codable, Sendable, Hashable, Identifiable {
    public let number: Int
    public let name: String
    public let overview: String
    public let still: URL?
    public let airDate: String?
    public let runtime: Int?
    public let rating: Double?
    public var id: Int { number }
}

public struct TMDBSeasonDetail: Codable, Sendable, Hashable {
    public let number: Int
    public let name: String
    public let overview: String
    public let poster: URL?
    public let year: Int?
    public let episodes: [TMDBEpisode]

    enum CodingKeys: String, CodingKey {
        case number, name, overview, poster, year, episodes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        number = try container.decode(Int.self, forKey: .number)
        name = try container.decode(String.self, forKey: .name)
        overview = try container.decodeIfPresent(String.self, forKey: .overview) ?? ""
        poster = try container.decodeIfPresent(URL.self, forKey: .poster)
        year = try container.decodeIfPresent(Int.self, forKey: .year)
        episodes = try container.decodeIfPresent([TMDBEpisode].self, forKey: .episodes) ?? []
    }
}

public struct TMDBDetails: Codable, Sendable, Hashable {
    public let mediaType: TMDBMediaType
    public let id: Int
    public let name: String
    public let originalName: String
    public let tagline: String
    public let overview: String
    public let year: Int?
    public let date: String?
    public let genres: [String]
    public let genreItems: [TMDBGenreItem]
    public let runtime: Int?
    public let rating: Double?
    public let voteCount: Int
    public let countries: [String]
    public let status: String?
    public let poster: URL?
    public let backdrop: URL?
    public let logo: URL?
    public let heroPoster: URL?
    public let trailer: TMDBTrailer?
    public let stills: [URL]
    public let studios: [TMDBStudio]
    public let cast: [TMDBPersonCredit]
    public let crew: [TMDBPersonCredit]
    public let networks: [String]
    public let seasons: [TMDBSeasonSummary]
    public let season: TMDBSeasonDetail?
    public let recommendations: [TMDBCard]
    public let link: URL?

    enum CodingKeys: String, CodingKey {
        case mediaType, id, name, originalName, tagline, overview, year, date, genres, genreItems,
             runtime, rating, voteCount, countries, status, poster, backdrop, logo, heroPoster,
             trailer, stills, studios, cast, crew, networks, seasons, season, recommendations, link
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mediaType = try container.decode(TMDBMediaType.self, forKey: .mediaType)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        originalName = try container.decodeIfPresent(String.self, forKey: .originalName) ?? ""
        tagline = try container.decodeIfPresent(String.self, forKey: .tagline) ?? ""
        overview = try container.decodeIfPresent(String.self, forKey: .overview) ?? ""
        year = try container.decodeIfPresent(Int.self, forKey: .year)
        date = try container.decodeIfPresent(String.self, forKey: .date)
        genres = try container.decodeIfPresent([String].self, forKey: .genres) ?? []
        genreItems = try container.decodeIfPresent([TMDBGenreItem].self, forKey: .genreItems) ?? []
        runtime = try container.decodeIfPresent(Int.self, forKey: .runtime)
        rating = try container.decodeIfPresent(Double.self, forKey: .rating)
        voteCount = try container.decodeIfPresent(Int.self, forKey: .voteCount) ?? 0
        countries = try container.decodeIfPresent([String].self, forKey: .countries) ?? []
        status = try container.decodeIfPresent(String.self, forKey: .status)
        poster = try container.decodeIfPresent(URL.self, forKey: .poster)
        backdrop = try container.decodeIfPresent(URL.self, forKey: .backdrop)
        logo = try container.decodeIfPresent(URL.self, forKey: .logo)
        heroPoster = try container.decodeIfPresent(URL.self, forKey: .heroPoster)
        trailer = try container.decodeIfPresent(TMDBTrailer.self, forKey: .trailer)
        stills = try container.decodeIfPresent([URL].self, forKey: .stills) ?? []
        studios = try container.decodeIfPresent([TMDBStudio].self, forKey: .studios) ?? []
        cast = try container.decodeIfPresent([TMDBPersonCredit].self, forKey: .cast) ?? []
        crew = try container.decodeIfPresent([TMDBPersonCredit].self, forKey: .crew) ?? []
        networks = try container.decodeIfPresent([String].self, forKey: .networks) ?? []
        seasons = try container.decodeIfPresent([TMDBSeasonSummary].self, forKey: .seasons) ?? []
        season = try container.decodeIfPresent(TMDBSeasonDetail.self, forKey: .season)
        recommendations = try container.decodeIfPresent([TMDBCard].self, forKey: .recommendations) ?? []
        link = try container.decodeIfPresent(URL.self, forKey: .link)
    }
}

public struct TMDBCatalogPage: Codable, Sendable {
    public let items: [TMDBCard]
    public let page: Int
    public let totalPages: Int
}

public struct TMDBPersonCard: Codable, Sendable, Hashable, Identifiable {
    public let id: Int
    public let name: String
    public let profile: URL?
    public let works: [TMDBCard]

    enum CodingKeys: String, CodingKey { case id, name, profile, works }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        profile = try container.decodeIfPresent(URL.self, forKey: .profile)
        works = try container.decodeIfPresent([TMDBCard].self, forKey: .works) ?? []
    }
}

public struct TMDBBrand: Codable, Sendable, Hashable, Identifiable {
    public let feed: String
    public let name: String
    public let logo: URL?
    public var id: String { feed }
}

public struct TMDBCollections: Codable, Sendable {
    public let people: [TMDBPersonCard]
    public let networks: [TMDBBrand]
    public let companies: [TMDBBrand]

    enum CodingKeys: String, CodingKey { case people, networks, companies }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        people = try container.decodeIfPresent([TMDBPersonCard].self, forKey: .people) ?? []
        networks = try container.decodeIfPresent([TMDBBrand].self, forKey: .networks) ?? []
        companies = try container.decodeIfPresent([TMDBBrand].self, forKey: .companies) ?? []
    }
}

public struct TMDBProfileWork: Codable, Sendable, Hashable {
    public let item: TMDBCard
    public let date: String?
    public let roles: [String]
    public let departments: [String]

    enum CodingKeys: String, CodingKey { case item, date, roles, departments }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        item = try container.decode(TMDBCard.self, forKey: .item)
        date = try container.decodeIfPresent(String.self, forKey: .date)
        roles = try container.decodeIfPresent([String].self, forKey: .roles) ?? []
        departments = try container.decodeIfPresent([String].self, forKey: .departments) ?? []
    }
}

public struct TMDBProfile: Codable, Sendable {
    public let id: Int
    public let name: String
    public let profile: URL?
    public let biography: String
    public let birthday: String?
    public let birthplace: String?
    public let department: String?
    public let instagram: String?
    public let works: [TMDBProfileWork]

    enum CodingKeys: String, CodingKey {
        case id, name, profile, biography, birthday, birthplace, department, instagram, works
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        profile = try container.decodeIfPresent(URL.self, forKey: .profile)
        biography = try container.decodeIfPresent(String.self, forKey: .biography) ?? ""
        birthday = try container.decodeIfPresent(String.self, forKey: .birthday)
        birthplace = try container.decodeIfPresent(String.self, forKey: .birthplace)
        department = try container.decodeIfPresent(String.self, forKey: .department)
        instagram = try container.decodeIfPresent(String.self, forKey: .instagram)
        works = try container.decodeIfPresent([TMDBProfileWork].self, forKey: .works) ?? []
    }
}

public struct TMDBKeyword: Codable, Sendable, Hashable {
    public let id: Int
    public let name: String
}

public struct TMDBCatalogSearchResult: Codable, Sendable {
    public let items: [TMDBCard]
    public let people: [TMDBPersonCard]
    public let keywords: [TMDBKeyword]
    public let page: Int
    public let totalPages: Int

    enum CodingKeys: String, CodingKey { case items, people, keywords, page, totalPages }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([TMDBCard].self, forKey: .items) ?? []
        people = try container.decodeIfPresent([TMDBPersonCard].self, forKey: .people) ?? []
        keywords = try container.decodeIfPresent([TMDBKeyword].self, forKey: .keywords) ?? []
        page = try container.decodeIfPresent(Int.self, forKey: .page) ?? 1
        totalPages = try container.decodeIfPresent(Int.self, forKey: .totalPages) ?? 1
    }
}

public struct TMDBSourcesEntry: Codable, Sendable, Hashable, Identifiable {
    public let source: String
    public let sourceName: String
    public let item: String
    public let title: String
    public let year: String?
    public let season: Int?
    public let seen: Int
    public var id: String { "\(source)|\(item)" }
}

/// `POST /v1/match` request. Only `title` is required; the rest narrows the match.
/// `language` is filled from the client's language when left nil.
public struct TMDBMatchRequest: Codable, Sendable {
    public var title: String
    public var year: String?
    public var type: TMDBMediaType?
    public var remarks: String?
    public var synopsis: String?
    public var area: String?
    public var category: String?
    public var episodes: [String]?
    public var language: String?
    public var source: TMDBMatchSource?
    public var item: String?

    public init(title: String, year: String? = nil, type: TMDBMediaType? = nil, remarks: String? = nil,
                synopsis: String? = nil, area: String? = nil, category: String? = nil,
                episodes: [String]? = nil, language: String? = nil,
                source: TMDBMatchSource? = nil, item: String? = nil) {
        self.title = title
        self.year = year
        self.type = type
        self.remarks = remarks
        self.synopsis = synopsis
        self.area = area
        self.category = category
        self.episodes = episodes
        self.language = language
        self.source = source
        self.item = item
    }

    enum CodingKeys: String, CodingKey {
        case title, year, type, remarks, synopsis, area, category, episodes, language, source, item
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(year, forKey: .year)
        try container.encodeIfPresent(type, forKey: .type)
        try container.encodeIfPresent(remarks, forKey: .remarks)
        try container.encodeIfPresent(synopsis, forKey: .synopsis)
        try container.encodeIfPresent(area, forKey: .area)
        try container.encodeIfPresent(category, forKey: .category)
        try container.encodeIfPresent(episodes, forKey: .episodes)
        try container.encodeIfPresent(language, forKey: .language)
        try container.encodeIfPresent(source, forKey: .source)
        try container.encodeIfPresent(item, forKey: .item)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        year = try container.decodeIfPresent(String.self, forKey: .year)
        type = try container.decodeIfPresent(TMDBMediaType.self, forKey: .type)
        remarks = try container.decodeIfPresent(String.self, forKey: .remarks)
        synopsis = try container.decodeIfPresent(String.self, forKey: .synopsis)
        area = try container.decodeIfPresent(String.self, forKey: .area)
        category = try container.decodeIfPresent(String.self, forKey: .category)
        episodes = try container.decodeIfPresent([String].self, forKey: .episodes)
        language = try container.decodeIfPresent(String.self, forKey: .language)
        source = try container.decodeIfPresent(TMDBMatchSource.self, forKey: .source)
        item = try container.decodeIfPresent(String.self, forKey: .item)
    }
}

public struct TMDBMatchSource: Codable, Sendable {
    public let key: String
    public let name: String

    public init(key: String, name: String) {
        self.key = key
        self.name = name
    }
}

public struct TMDBMatch: Codable, Sendable {
    public let mediaType: TMDBMediaType
    public let id: Int
    public let season: Int?
    public let numbering: String?
    public let offset: Int
    public let confidence: Double
    public let unmatched: String

    enum CodingKeys: String, CodingKey {
        case mediaType, id, season, numbering, offset, confidence, unmatched
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mediaType = try container.decode(TMDBMediaType.self, forKey: .mediaType)
        id = try container.decode(Int.self, forKey: .id)
        season = try container.decodeIfPresent(Int.self, forKey: .season)
        numbering = try container.decodeIfPresent(String.self, forKey: .numbering)
        offset = try container.decodeIfPresent(Int.self, forKey: .offset) ?? 0
        confidence = try container.decode(Double.self, forKey: .confidence)
        unmatched = try container.decodeIfPresent(String.self, forKey: .unmatched) ?? ""
    }
}

public struct TMDBMatchResult: Codable, Sendable {
    public let status: String
    public let match: TMDBMatch?
    public let season: Int?
    public let numbering: String?
    public let unmatched: String
    public let candidates: [TMDBCard]
    public let details: TMDBDetails?
    public let cached: Bool

    enum CodingKeys: String, CodingKey {
        case status, match, season, numbering, unmatched, candidates, details, cached
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(String.self, forKey: .status)
        match = try container.decodeIfPresent(TMDBMatch.self, forKey: .match)
        season = try container.decodeIfPresent(Int.self, forKey: .season)
        numbering = try container.decodeIfPresent(String.self, forKey: .numbering)
        unmatched = try container.decodeIfPresent(String.self, forKey: .unmatched) ?? ""
        candidates = try container.decodeIfPresent([TMDBCard].self, forKey: .candidates) ?? []
        details = try container.decodeIfPresent(TMDBDetails.self, forKey: .details)
        cached = try container.decodeIfPresent(Bool.self, forKey: .cached) ?? false
    }

    /// `true` only when the agent was confident enough to name one title.
    public var isMatched: Bool { status == "matched" && match != nil }
}

public struct TMDBMatchProgress: Codable, Sendable {
    public let step: String
    public let turn: Int?
    public let query: String?
    public let name: String?
    public let year: Int?
    public let season: Int?

    enum CodingKeys: String, CodingKey { case step, turn, query, name, year, season }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        step = try container.decode(String.self, forKey: .step)
        turn = try container.decodeIfPresent(Int.self, forKey: .turn)
        query = try container.decodeIfPresent(String.self, forKey: .query)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        year = try container.decodeIfPresent(Int.self, forKey: .year)
        season = try container.decodeIfPresent(Int.self, forKey: .season)
    }
}

/// One line of the `POST /v1/match` NDJSON stream.
public enum TMDBMatchEvent: Sendable {
    case progress(TMDBMatchProgress)
    case result(TMDBMatchResult)
    case error(TMDBClientError)

    /// Parses one NDJSON line; `nil` for blank or unrecognised lines.
    public static func parse(line: String) -> TMDBMatchEvent? {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let data = text.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = raw["type"] as? String else { return nil }
        let decoder = JSONDecoder()
        switch type {
        case "progress":
            guard let progress = try? decoder.decode(TMDBMatchProgress.self, from: data) else { return nil }
            return .progress(progress)
        case "result":
            guard let result = try? decoder.decode(TMDBMatchResult.self, from: data) else { return nil }
            return .result(result)
        case "error":
            let code = raw["code"] as? String ?? "internal"
            let message = raw["message"] as? String ?? ""
            return .error(TMDBClientError.fromMatchCode(code, message: message))
        default:
            return nil
        }
    }
}

/// `POST /v1/link`: the viewer picked one of the candidates by hand.
public struct TMDBLinkRequest: Codable, Sendable {
    public let request: TMDBMatchRequest
    public let mediaType: TMDBMediaType
    public let id: Int
    public let season: Int?

    public init(request: TMDBMatchRequest, mediaType: TMDBMediaType, id: Int, season: Int? = nil) {
        self.request = request
        self.mediaType = mediaType
        self.id = id
        self.season = season
    }

    enum CodingKeys: String, CodingKey { case request, mediaType, id, season }

    /// No nulls on the wire: a missing season is omitted, like `TMDBMatchRequest`.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(request, forKey: .request)
        try container.encode(mediaType, forKey: .mediaType)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(season, forKey: .season)
    }

    /// The link for a viewer-picked title: the original match request with the
    /// source video filled in. `/v1/link` rejects the call without both a
    /// source (`key`) and an `item`, so callers must have a source video to link.
    public static func pick(request: TMDBMatchRequest, sourceKey: String, sourceName: String,
                            item: String, card: TMDBCard, season: Int?) -> TMDBLinkRequest {
        var filled = request
        filled.source = TMDBMatchSource(key: sourceKey, name: sourceName)
        filled.item = item
        return TMDBLinkRequest(request: filled, mediaType: card.mediaType, id: card.id, season: season)
    }
}

/// What a detail page needs to correct a match: the original match request
/// plus the source video it was matched for. The season is passed at link
/// time (it changes when the viewer picks another season), not stored here.
public struct TMDBLinkContext: Sendable {
    public let request: TMDBMatchRequest
    public let sourceKey: String
    public let sourceName: String
    public let item: String

    public init(request: TMDBMatchRequest, sourceKey: String, sourceName: String, item: String) {
        self.request = request
        self.sourceKey = sourceKey
        self.sourceName = sourceName
        self.item = item
    }

    public func link(for card: TMDBCard, season: Int?) -> TMDBLinkRequest {
        TMDBLinkRequest.pick(request: request, sourceKey: sourceKey, sourceName: sourceName,
                             item: item, card: card, season: season)
    }
}
