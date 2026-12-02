import Foundation

/// Configuration for the TMDB Worker. The base URL is user-overridable in
/// Settings (Advanced → TMDB Worker) and stored in UserDefaults; the default
/// is the deployed Worker. Nothing here holds a key or token — the Worker
/// keeps `TMDB_TOKEN` server-side.
public enum TMDBConfiguration {
    public static let defaultBaseURLString = "https://haomovie.lauranthao.workers.dev"
    public static let baseURLDefaultsKey = "tmdb.baseURL"

    public static var defaultBaseURL: URL {
        // The literal is a constant of this module, so the force-unwrap cannot fail.
        // swiftlint:disable:next force_unwrapping
        URL(string: defaultBaseURLString)!
    }

    /// The stored override when it parses as an http(s) URL with a host, else the default.
    public static var baseURL: URL {
        guard let raw = UserDefaults.standard.string(forKey: baseURLDefaultsKey),
              !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else { return defaultBaseURL }
        return url
    }

    /// TMDB language for this device: `zh-Hans` → `zh-CN`, `zh-Hant` → `zh-TW`,
    /// `ja` → `ja-JP`, everything else → `en-US`.
    public static var language: String {
        switch L10n.resolvedLanguage() {
        case "zh-Hans": return "zh-CN"
        case "zh-Hant": return "zh-TW"
        case "ja": return "ja-JP"
        default: return "en-US"
        }
    }
}

public enum TMDBClientError: Error, Sendable, Equatable {
    case invalidBaseURL
    case network(String)
    case http(Int)
    case badRequest(String)
    case notFound
    case personUnavailable
    case rateLimited
    case upstream
    case modelError(String)
    case busy
    case invalidResponse
    case decoding(String)
    case matchError(code: String, message: String)

    /// Maps a `POST /v1/match` NDJSON error line to the semantic case.
    public static func fromMatchCode(_ code: String, message: String) -> TMDBClientError {
        switch code {
        case "busy": return .busy
        case "model": return .modelError(message)
        case "upstream": return .upstream
        case "person_unavailable": return .personUnavailable
        case "bad_request": return .badRequest(message)
        default: return .matchError(code: code, message: message)
        }
    }
}

extension TMDBClientError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL: return "The TMDB Worker address is not a valid URL."
        case .network(let message): return message
        case .http(let status): return "The TMDB Worker returned HTTP \(status)."
        case .badRequest(let message): return message.isEmpty ? "The request was rejected." : message
        case .notFound: return "That title was not found on TMDB."
        case .personUnavailable: return "TMDB person details are temporarily unavailable."
        case .rateLimited: return "Too many TMDB requests. Please wait a moment and try again."
        case .upstream: return "TMDB is not responding right now."
        case .modelError(let message): return message.isEmpty ? "The title matcher failed." : message
        case .busy: return "The title matcher is busy. Please try again shortly."
        case .invalidResponse: return "The TMDB Worker returned an unexpected response."
        case .decoding(let message): return message
        case .matchError(_, let message): return message.isEmpty ? "The title matcher failed." : message
        }
    }
}

/// Query parameters for `GET /v1/catalog/search`. Only the fields the endpoint
/// needs for a given `mode` are sent; every field is optional.
public struct TMDBCatalogQuery: Sendable, Equatable {
    public var mode: String
    /// `movie`, `tv` or `person` — a plain string because `person` is not a media type.
    public var kind: String?
    public var q: String?
    public var page: Int?
    public var feed: String?
    public var id: Int?
    public var genres: String?
    public var originalLanguage: String?
    public var region: String?
    /// The Worker's minimum average rating, a whole number 0–10: `String(7.0)`
    /// would read `"7.0"`, which the Worker rejects as a non-integer.
    public var rating: Int?
    public var votes: Int?
    public var minRuntime: Int?
    public var maxRuntime: Int?
    public var networks: String?
    public var companies: String?
    public var keywords: String?
    public var from: String?
    public var to: String?
    public var sort: String?

    public init(mode: String) { self.mode = mode }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = [URLQueryItem(name: "mode", value: mode)]
        if let kind { items.append(URLQueryItem(name: "kind", value: kind)) }
        if let q { items.append(URLQueryItem(name: "q", value: q)) }
        if let page { items.append(URLQueryItem(name: "page", value: String(page))) }
        if let feed { items.append(URLQueryItem(name: "feed", value: feed)) }
        if let id { items.append(URLQueryItem(name: "id", value: String(id))) }
        if let genres { items.append(URLQueryItem(name: "genres", value: genres)) }
        if let originalLanguage { items.append(URLQueryItem(name: "originalLanguage", value: originalLanguage)) }
        if let region { items.append(URLQueryItem(name: "region", value: region)) }
        if let rating { items.append(URLQueryItem(name: "rating", value: String(rating))) }
        if let votes { items.append(URLQueryItem(name: "votes", value: String(votes))) }
        if let minRuntime { items.append(URLQueryItem(name: "minRuntime", value: String(minRuntime))) }
        if let maxRuntime { items.append(URLQueryItem(name: "maxRuntime", value: String(maxRuntime))) }
        if let networks { items.append(URLQueryItem(name: "networks", value: networks)) }
        if let companies { items.append(URLQueryItem(name: "companies", value: companies)) }
        if let keywords { items.append(URLQueryItem(name: "keywords", value: keywords)) }
        if let from { items.append(URLQueryItem(name: "from", value: from)) }
        if let to { items.append(URLQueryItem(name: "to", value: to)) }
        if let sort { items.append(URLQueryItem(name: "sort", value: sort)) }
        return items
    }
}

/// Thin client for the HAo Movie TMDB Worker (`worker-tmdb/API.md`).
/// `URLSession` and the base URL are injected so tests can stub them;
/// the client never retries 429s and never stores a key or token.
public struct TMDBClient: Sendable {
    public let session: URLSession
    public let baseURL: URL
    public let language: String

    public init(session: URLSession = .shared,
                baseURL: URL = TMDBConfiguration.baseURL,
                language: String = TMDBConfiguration.language) {
        self.session = session
        self.baseURL = baseURL
        self.language = language
    }

    // MARK: - GET endpoints

    /// `GET /v1/details?type=movie|tv&id=…[&season=N]`
    public func details(type: TMDBMediaType, id: Int, season: Int? = nil,
                        language: String? = nil) async throws -> TMDBDetails {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "type", value: type.rawValue),
            URLQueryItem(name: "id", value: String(id)),
            URLQueryItem(name: "language", value: language ?? self.language),
        ]
        if let season { items.append(URLQueryItem(name: "season", value: String(season))) }
        return try await get(path: "v1/details", query: items)
    }

    /// `GET /v1/catalog?feed=…&page=…` — trending, popular, top_rated, now_playing,
    /// on_the_air, animation, coming_soon, chinese_tv, korean_tv, variety, people, …
    public func catalog(feed: String, page: Int = 1, language: String? = nil) async throws -> TMDBCatalogPage {
        try await get(path: "v1/catalog", query: [
            URLQueryItem(name: "feed", value: feed),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "language", value: language ?? self.language),
        ])
    }

    /// `GET /v1/catalog/collections` — people, networks, companies.
    public func collections(language: String? = nil) async throws -> TMDBCollections {
        try await get(path: "v1/catalog/collections", query: [
            URLQueryItem(name: "language", value: language ?? self.language),
        ])
    }

    /// `GET /v1/catalog/search` with an arbitrary query (discover filters live here).
    public func catalogSearch(_ query: TMDBCatalogQuery, language: String? = nil) async throws -> TMDBCatalogSearchResult {
        var items = query.queryItems
        items.append(URLQueryItem(name: "language", value: language ?? self.language))
        return try await get(path: "v1/catalog/search", query: items)
    }

    /// `GET /v1/catalog/search?mode=search` — titles; each card carries `sources`.
    public func searchCatalog(q: String, kind: TMDBMediaType? = nil, page: Int = 1,
                              language: String? = nil) async throws -> TMDBCatalogSearchResult {
        var query = TMDBCatalogQuery(mode: "search")
        query.q = q
        query.kind = kind?.rawValue
        query.page = page
        return try await catalogSearch(query, language: language)
    }

    /// `GET /v1/catalog/search?mode=recommend` — recommendations for a feed.
    public func recommendCatalog(feed: String, kind: TMDBMediaType? = nil, page: Int = 1,
                                 language: String? = nil) async throws -> TMDBCatalogSearchResult {
        var query = TMDBCatalogQuery(mode: "recommend")
        query.feed = feed
        query.kind = kind?.rawValue
        query.page = page
        return try await catalogSearch(query, language: language)
    }

    /// `GET /v1/catalog/search?mode=person` — one person's works (up to 200,
    /// by popularity), as `items`; `people` and `keywords` come back empty.
    public func personCatalog(id: Int, language: String? = nil) async throws -> TMDBCatalogSearchResult {
        var query = TMDBCatalogQuery(mode: "person")
        query.id = id
        return try await catalogSearch(query, language: language)
    }

    /// `GET /v1/catalog/search?mode=keywords` — keyword autocomplete.
    public func keywordsCatalog(q: String, page: Int = 1,
                                language: String? = nil) async throws -> TMDBCatalogSearchResult {
        var query = TMDBCatalogQuery(mode: "keywords")
        query.q = q
        query.page = page
        return try await catalogSearch(query, language: language)
    }

    /// `GET /v1/search?q=…` — title search, cards carry `sources`.
    public func search(query: String, language: String? = nil) async throws -> [TMDBCard] {
        try await get(path: "v1/search", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "language", value: language ?? self.language),
        ])
    }

    /// `GET /v1/sources?type=…&id=…` — source videos linked to a TMDB title.
    public func sources(type: TMDBMediaType, id: Int) async throws -> [TMDBSourcesEntry] {
        try await get(path: "v1/sources", query: [
            URLQueryItem(name: "type", value: type.rawValue),
            URLQueryItem(name: "id", value: String(id)),
        ])
    }

    /// `GET /v1/catalog/search?mode=profile&id=…` — person page (biography, works).
    /// There is no `/v1/profile` route: the Worker serves profiles through the
    /// catalog search's profile mode.
    public func profile(id: Int, language: String? = nil) async throws -> TMDBProfile {
        try await get(path: "v1/catalog/search", query: [
            URLQueryItem(name: "mode", value: "profile"),
            URLQueryItem(name: "id", value: String(id)),
            URLQueryItem(name: "language", value: language ?? self.language),
        ])
    }

    // MARK: - Match / link

    /// `POST /v1/match` as an NDJSON event stream. Progress events arrive while
    /// the agent searches; the terminal event is either `.result` or `.error`.
    /// The request runs up to ~300s on a cold match; callers should show the
    /// progress steps, not a spinner that times out early.
    public func matchEvents(_ request: TMDBMatchRequest) -> AsyncThrowingStream<TMDBMatchEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var filled = request
                    if filled.language == nil { filled.language = language }
                    let url = baseURL.appendingPathComponent("v1/match")
                    var urlRequest = URLRequest(url: url, timeoutInterval: 300)
                    urlRequest.httpMethod = "POST"
                    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    urlRequest.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
                    urlRequest.httpBody = try JSONEncoder().encode(filled)
                    let (bytes, response): (URLSession.AsyncBytes, URLResponse)
                    do {
                        (bytes, response) = try await session.bytes(for: urlRequest)
                    } catch let error as URLError {
                        throw TMDBClientError.network(error.localizedDescription)
                    }
                    guard let http = response as? HTTPURLResponse else {
                        throw TMDBClientError.invalidResponse
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        throw Self.error(forStatus: http.statusCode, data: nil)
                    }
                    var sawResult = false
                    for try await line in bytes.lines {
                        guard let event = TMDBMatchEvent.parse(line: line) else { continue }
                        if case .result = event { sawResult = true }
                        continuation.yield(event)
                    }
                    if !sawResult {
                        throw TMDBClientError.invalidResponse
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// `POST /v1/match`, returning only the terminal result.
    /// Throws `.busy`, `.modelError`, `.upstream` or `.personUnavailable`
    /// when the stream ends with an error line.
    public func match(_ request: TMDBMatchRequest) async throws -> TMDBMatchResult {
        for try await event in matchEvents(request) {
            switch event {
            case .result(let result): return result
            case .error(let error): throw error
            case .progress: continue
            }
        }
        throw TMDBClientError.invalidResponse
    }

    /// `POST /v1/link` — the viewer picked one candidate by hand. 204, no body.
    /// `/v1/link` rejects a request without both a source (`key`) and an `item`,
    /// so a request built without a source video is refused here, before any
    /// network call. Production callers go through `TMDBLinkRequest.pick()` /
    /// `TMDBLinkContext.link()`, which always fill both.
    public func link(_ request: TMDBLinkRequest) async throws {
        guard let key = request.request.source?.key, !key.isEmpty,
              let item = request.request.item, !item.isEmpty else {
            throw TMDBClientError.badRequest("A link needs the source video it corrects.")
        }
        var urlRequest = URLRequest(url: baseURL.appendingPathComponent("v1/link"), timeoutInterval: 30)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)
        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse else {
            throw TMDBClientError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.error(forStatus: http.statusCode, data: data)
        }
    }

    // MARK: - Private

    private func get<T: Decodable>(path: String, query: [URLQueryItem]) async throws -> T {
        var components = URLComponents(url: baseURL.appendingPathComponent(path),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = query.isEmpty ? nil : query
        guard let url = components?.url else { throw TMDBClientError.invalidBaseURL }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw TMDBClientError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw TMDBClientError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.error(forStatus: http.statusCode, data: data)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw TMDBClientError.decoding(error.localizedDescription)
        }
    }

    private static func error(forStatus status: Int, data: Data?) -> TMDBClientError {
        let message: String? = {
            guard let data, !data.isEmpty,
                  let body = try? JSONDecoder().decode(TMDBErrorBody.self, from: data) else { return nil }
            return body.error
        }()
        switch status {
        case 400:
            if message == "Person unavailable" { return .personUnavailable }
            return .badRequest(message ?? "")
        case 404: return .notFound
        case 429: return .rateLimited
        case 502: return .upstream
        default: return .http(status)
        }
    }

    private struct TMDBErrorBody: Decodable {
        let error: String?
    }
}
