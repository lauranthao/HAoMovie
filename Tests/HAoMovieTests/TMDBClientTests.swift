import XCTest
@testable import HAoMovie

/// Tests for `TMDBClient` / `TMDBModels` against the Worker contract
/// (`worker-tmdb/API.md`). Decoding tests use fixed JSON fixtures shaped like
/// the real responses; flow tests run the client against a stubbed
/// `URLProtocol` that lives only in this file.
@MainActor
final class TMDBClientTests: XCTestCase {

    // MARK: - Stub transport

    private final class StubURLProtocol: URLProtocol {
        // Test-only shared stub state, set on the main actor in setUp/each
        // test and read back after the request completes; Swift 6 forbids
        // plain mutable statics, hence `nonisolated(unsafe)`.
        nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
        nonisolated(unsafe) static var lastRequest: URLRequest?
        /// The request body in either form: `URLSession.bytes(for:)` hands
        /// the protocol an `httpBodyStream`, not `httpBody`, so reading only
        /// `httpBody` sees nil even though the client sent a body.
        nonisolated(unsafe) static var lastBody: Data?

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let handler = Self.handler else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            do {
                Self.lastRequest = request
                Self.lastBody = request.httpBody ?? request.httpBodyStream.map(Self.readStream)
                let (response, data) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        private static func readStream(_ stream: InputStream) -> Data {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            return data
        }

        override func stopLoading() {}
    }

    override func setUp() {
        super.setUp()
        StubURLProtocol.handler = nil
        StubURLProtocol.lastRequest = nil
        StubURLProtocol.lastBody = nil
    }

    override func tearDown() {
        StubURLProtocol.handler = nil
        StubURLProtocol.lastRequest = nil
        StubURLProtocol.lastBody = nil
        super.tearDown()
    }

    private func makeClient() -> TMDBClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        return TMDBClient(session: session,
                          baseURL: URL(string: "https://worker.test")!,
                          language: "zh-CN")
    }

    private static func respond(json: String, status: Int = 200) -> (HTTPURLResponse, Data) {
        // The URL literal is a constant, so the force-unwrap cannot fail.
        let response = HTTPURLResponse(url: URL(string: "https://worker.test/v1/x")!,
                                       statusCode: status, httpVersion: nil, headerFields: nil)!
        return (response, Data(json.utf8))
    }

    private func query(of url: URL?) -> [String: String] {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else { return [:] }
        return Dictionary(uniqueKeysWithValues: items.compactMap { item in
            item.value.map { (item.name, $0) }
        })
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    // MARK: - Fixtures (shaped like worker-tmdb/API.md)

    private static var movieDetailsJSON: String {
        """
        {
          "mediaType": "movie", "id": 123, "name": "流浪地球", "originalName": "流浪地球",
          "tagline": "", "overview": "太阳即将毁灭。", "year": 2019, "date": "2019-02-05",
          "genres": ["科幻"], "genreItems": [{"id": 878, "name": "科幻"}],
          "runtime": 125, "rating": 8.0, "voteCount": 1234, "countries": ["中国"],
          "status": "Released",
          "poster": "https://image.tmdb.org/t/p/w500/poster.jpg",
          "backdrop": "https://image.tmdb.org/t/p/original/backdrop.jpg",
          "logo": null, "heroPoster": null,
          "trailer": {"site": "YouTube", "key": "abc123"},
          "stills": ["https://image.tmdb.org/t/p/w500/still1.jpg"],
          "studios": [{"id": 1, "kind": "production", "name": "中影", "logo": null}],
          "cast": [{"id": 10, "name": "吴京", "role": "刘培强", "profile": null}],
          "crew": [{"id": 11, "name": "郭帆", "role": "导演", "profile": null}],
          "networks": [], "seasons": [], "season": null,
          "recommendations": [{"mediaType": "movie", "id": 456, "name": "流浪地球2", "originalName": "流浪地球2", "year": 2023, "poster": null, "backdrop": null, "overview": "", "rating": 8.4, "genreIDs": [878], "sources": 3}],
          "link": "https://www.themoviedb.org/movie/123"
        }
        """
    }

    private static var tvDetailsJSON: String {
        """
        {
          "mediaType": "tv", "id": 7, "name": "测试剧", "originalName": "Test Show",
          "tagline": "", "overview": "", "year": 2024, "date": "2024-01-01",
          "genres": ["剧情"], "genreItems": [{"id": 18, "name": "剧情"}],
          "runtime": null, "rating": 7.5, "voteCount": 42, "countries": ["中国"],
          "status": "Returning Series",
          "poster": null, "backdrop": null, "logo": null, "heroPoster": null,
          "trailer": null, "stills": [], "studios": [], "cast": [], "crew": [],
          "networks": ["央视"],
          "seasons": [{"number": 1, "name": "第 1 季", "episodeCount": 12, "year": 2024, "poster": null},
                      {"number": 2, "name": "第 2 季", "episodeCount": 10, "year": 2025, "poster": null}],
          "season": {"number": 2, "name": "第 2 季", "overview": "", "poster": null, "year": 2025,
                     "episodes": [{"number": 1, "name": "第一集", "overview": "", "still": null, "airDate": "2025-01-01", "runtime": 45, "rating": 8.1}]},
          "recommendations": [],
          "link": "https://www.themoviedb.org/tv/7"
        }
        """
    }

    // MARK: - Decoding: details

    func testMovieDetailsDecodes() throws {
        let details = try decode(TMDBDetails.self, Self.movieDetailsJSON)
        XCTAssertEqual(details.mediaType, .movie)
        XCTAssertEqual(details.id, 123)
        XCTAssertEqual(details.name, "流浪地球")
        XCTAssertEqual(details.year, 2019)
        XCTAssertEqual(details.runtime, 125)
        XCTAssertEqual(details.rating, 8.0)
        XCTAssertEqual(details.voteCount, 1234)
        XCTAssertEqual(details.genres, ["科幻"])
        XCTAssertEqual(details.genreItems, [TMDBGenreItem(id: 878, name: "科幻")])
        XCTAssertEqual(details.cast.count, 1)
        XCTAssertEqual(details.cast.first?.role, "刘培强")
        XCTAssertEqual(details.crew.first?.name, "郭帆")
        XCTAssertEqual(details.trailer?.url?.absoluteString, "https://www.youtube.com/watch?v=abc123")
        XCTAssertEqual(details.stills.count, 1)
        XCTAssertEqual(details.recommendations.count, 1)
        XCTAssertEqual(details.recommendations.first?.sources, 3)
        XCTAssertEqual(details.link?.host, "www.themoviedb.org")
    }

    func testTVDetailsDecodesSeasonsAndEpisodes() throws {
        let details = try decode(TMDBDetails.self, Self.tvDetailsJSON)
        XCTAssertEqual(details.mediaType, .tv)
        XCTAssertEqual(details.seasons.count, 2)
        XCTAssertEqual(details.seasons[1].episodeCount, 10)
        XCTAssertEqual(details.networks, ["央视"])
        let season = try XCTUnwrap(details.season)
        XCTAssertEqual(season.number, 2)
        XCTAssertEqual(season.episodes.count, 1)
        XCTAssertEqual(season.episodes.first?.name, "第一集")
        XCTAssertEqual(season.episodes.first?.runtime, 45)
    }

    func testDetailsDecodesWithMissingOptionalFields() throws {
        let minimal = """
        {"mediaType": "movie", "id": 1, "name": "Minimal"}
        """
        let details = try decode(TMDBDetails.self, minimal)
        XCTAssertEqual(details.name, "Minimal")
        XCTAssertEqual(details.originalName, "")
        XCTAssertEqual(details.overview, "")
        XCTAssertEqual(details.genres, [])
        XCTAssertEqual(details.cast, [])
        XCTAssertEqual(details.recommendations, [])
        XCTAssertNil(details.rating)
        XCTAssertNil(details.poster)
    }

    // MARK: - Decoding: catalog / collections / search / profile / sources

    func testCatalogPageDecodes() throws {
        let json = """
        {"items": [{"mediaType": "movie", "id": 1, "name": "A", "originalName": "A", "year": 2024,
                    "poster": "https://image.tmdb.org/t/p/w500/a.jpg", "backdrop": null,
                    "overview": "", "rating": 7.0, "genreIDs": [28]}],
         "page": 1, "totalPages": 5}
        """
        let page = try decode(TMDBCatalogPage.self, json)
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(page.items.first?.genreIDs, [28])
        XCTAssertEqual(page.totalPages, 5)
    }

    func testCollectionsDecode() throws {
        let json = """
        {"people": [{"id": 10, "name": "吴京", "profile": null, "works": []}],
         "networks": [{"feed": "netflix", "name": "Netflix", "logo": null}],
         "companies": [{"feed": "a24", "name": "A24", "logo": null}]}
        """
        let collections = try decode(TMDBCollections.self, json)
        XCTAssertEqual(collections.people.count, 1)
        XCTAssertEqual(collections.networks.first?.feed, "netflix")
        XCTAssertEqual(collections.companies.first?.name, "A24")
    }

    func testCatalogSearchResultDecodes() throws {
        let json = """
        {"items": [{"mediaType": "tv", "id": 2, "name": "B", "originalName": "B", "year": null,
                    "poster": null, "backdrop": null, "overview": "", "rating": null, "genreIDs": null, "sources": 1}],
         "people": [{"id": 3, "name": "C", "profile": null, "works": []}],
         "keywords": [{"id": 4, "name": "太空"}],
         "page": 1, "totalPages": 1}
        """
        let result = try decode(TMDBCatalogSearchResult.self, json)
        XCTAssertEqual(result.items.first?.sources, 1)
        XCTAssertEqual(result.people.count, 1)
        XCTAssertEqual(result.keywords.first?.name, "太空")
    }

    func testProfileDecodes() throws {
        let json = """
        {"id": 10, "name": "吴京", "profile": null, "biography": "演员。",
         "birthday": "1974-04-03", "birthplace": "北京", "department": "Acting",
         "instagram": null,
         "works": [{"item": {"mediaType": "movie", "id": 123, "name": "流浪地球", "originalName": "流浪地球",
                              "year": 2019, "poster": null, "backdrop": null, "overview": "",
                              "rating": 8.0, "genreIDs": [878]},
                    "date": "2019-02-05", "roles": ["刘培强"], "departments": ["Acting"]}]}
        """
        let profile = try decode(TMDBProfile.self, json)
        XCTAssertEqual(profile.name, "吴京")
        XCTAssertEqual(profile.birthday, "1974-04-03")
        XCTAssertEqual(profile.works.count, 1)
        XCTAssertEqual(profile.works.first?.roles, ["刘培强"])
        XCTAssertEqual(profile.works.first?.item.id, 123)
    }

    func testSourcesDecodes() throws {
        let json = """
        [{"source": "sub1", "sourceName": "源一", "item": "x1", "title": "流浪地球",
          "year": "2019", "season": null, "seen": 2}]
        """
        let entries = try decode([TMDBSourcesEntry].self, json)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.sourceName, "源一")
        XCTAssertEqual(entries.first?.seen, 2)
    }

    // MARK: - Decoding: match

    func testMatchedResultDecodes() throws {
        let json = """
        {"type": "result", "status": "matched",
         "match": {"mediaType": "tv", "id": 7, "season": 2, "numbering": "S2", "offset": 0,
                   "confidence": 0.9, "unmatched": ""},
         "season": 2, "numbering": "S2", "unmatched": "", "candidates": [], "details": null, "cached": false}
        """
        let result = try decode(TMDBMatchResult.self, json)
        XCTAssertTrue(result.isMatched)
        XCTAssertEqual(result.match?.season, 2)
        XCTAssertEqual(result.match?.confidence, 0.9)
        XCTAssertFalse(result.cached)
    }

    func testAmbiguousResultIsNotMatched() throws {
        let json = """
        {"type": "result", "status": "ambiguous", "match": null, "season": null,
         "numbering": null, "unmatched": "",
         "candidates": [{"mediaType": "movie", "id": 1, "name": "A", "originalName": "A",
                         "year": 2020, "poster": null, "backdrop": null, "overview": "",
                         "rating": 7.0, "genreIDs": null}],
         "details": null, "cached": false}
        """
        let result = try decode(TMDBMatchResult.self, json)
        XCTAssertFalse(result.isMatched)
        XCTAssertEqual(result.candidates.count, 1)
    }

    func testAmbiguousResultDecodesCandidates() throws {
        let json = """
        {"type": "result", "status": "ambiguous", "match": null, "season": null,
         "numbering": null, "unmatched": "",
         "candidates": [{"mediaType": "movie", "id": 1, "name": "A", "originalName": "A",
                         "year": 2020, "poster": null, "backdrop": null, "overview": "",
                         "rating": 7.0, "genreIDs": null},
                        {"mediaType": "tv", "id": 2, "name": "B", "originalName": "B",
                         "year": 2021, "poster": null, "backdrop": null, "overview": "",
                         "rating": 8.0, "genreIDs": null}],
         "details": null, "cached": false}
        """
        let result = try decode(TMDBMatchResult.self, json)
        XCTAssertEqual(result.status, "ambiguous")
        XCTAssertFalse(result.isMatched)
        XCTAssertNil(result.match)
        XCTAssertNil(result.details)
        XCTAssertEqual(result.candidates.count, 2)
        XCTAssertEqual(result.candidates[0].name, "A")
        XCTAssertEqual(result.candidates[1].mediaType, .tv)
        XCTAssertEqual(result.candidates[1].year, 2021)
    }

    func testMatchProgressLineParses() {
        let line = #"{"type":"progress","step":"search","turn":1,"query":"流浪地球","name":null,"year":2019,"season":null}"#
        let event = TMDBMatchEvent.parse(line: line)
        guard case .progress(let progress) = event else {
            XCTFail("expected a progress event")
            return
        }
        XCTAssertEqual(progress.step, "search")
        XCTAssertEqual(progress.turn, 1)
        XCTAssertEqual(progress.query, "流浪地球")
        XCTAssertEqual(progress.year, 2019)
    }

    func testMatchErrorLineMapsBusyCode() {
        let line = #"{"type":"error","code":"busy","message":"Agent is busy"}"#
        let event = TMDBMatchEvent.parse(line: line)
        guard case .error(let error) = event else {
            XCTFail("expected an error event")
            return
        }
        XCTAssertEqual(error, .busy)
    }

    func testMatchErrorLineKeepsUnknownCode() {
        let line = #"{"type":"error","code":"weird","message":"boom"}"#
        let event = TMDBMatchEvent.parse(line: line)
        guard case .error(let error) = event else {
            XCTFail("expected an error event")
            return
        }
        XCTAssertEqual(error, .matchError(code: "weird", message: "boom"))
    }

    func testUnrecognisedLineParsesToNil() {
        XCTAssertNil(TMDBMatchEvent.parse(line: ""))
        XCTAssertNil(TMDBMatchEvent.parse(line: #"{"type":"unknown"}"#))
        XCTAssertNil(TMDBMatchEvent.parse(line: "not json"))
    }

    func testMatchRequestEncodesWithoutNulls() throws {
        let request = TMDBMatchRequest(title: "流浪地球", year: "2019", type: .movie)
        let data = try JSONEncoder().encode(request)
        let raw = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(raw.keys), ["title", "year", "type"])
        XCTAssertEqual(raw["title"] as? String, "流浪地球")
    }

    func testLinkRequestPickFillsSourceAndItem() throws {
        let request = TMDBMatchRequest(title: "庆余年", year: "2019", type: .tv)
        let card = try decode(TMDBCard.self, #"{"mediaType":"tv","id":999,"name":"庆余年","originalName":"庆余年","year":2019,"poster":null,"backdrop":null,"overview":"","rating":8.5,"genreIDs":null}"#)
        let link = TMDBLinkRequest.pick(request: request, sourceKey: "sub-1", sourceName: "某源",
                                        item: "vod-9", card: card, season: 2)
        XCTAssertEqual(link.request.title, "庆余年")
        XCTAssertEqual(link.request.source?.key, "sub-1")
        XCTAssertEqual(link.request.source?.name, "某源")
        XCTAssertEqual(link.request.item, "vod-9")
        XCTAssertEqual(link.mediaType, .tv)
        XCTAssertEqual(link.id, 999)
        XCTAssertEqual(link.season, 2)
        let data = try JSONEncoder().encode(link)
        let raw = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let inner = try XCTUnwrap(raw["request"] as? [String: Any])
        XCTAssertEqual((inner["source"] as? [String: Any])?["key"] as? String, "sub-1")
        XCTAssertEqual(inner["item"] as? String, "vod-9")
        XCTAssertEqual(raw["season"] as? Int, 2)
    }

    func testLinkRequestOmitsNilSeason() throws {
        let request = TMDBMatchRequest(title: "流浪地球", year: "2019", type: .movie)
        let link = TMDBLinkRequest(request: request, mediaType: .movie, id: 123)
        let data = try JSONEncoder().encode(link)
        let raw = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(raw["season"])
        XCTAssertEqual(Set(raw.keys), ["request", "mediaType", "id"])
    }

    // MARK: - Client flows (stubbed transport)

    func testDetailsBuildsURLAndDecodes() async throws {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: Self.movieDetailsJSON) }
        let details = try await client.details(type: .movie, id: 123)
        XCTAssertEqual(details.name, "流浪地球")
        let url = StubURLProtocol.lastRequest?.url
        XCTAssertEqual(url?.path, "/v1/details")
        let params = query(of: url)
        XCTAssertEqual(params["type"], "movie")
        XCTAssertEqual(params["id"], "123")
        XCTAssertEqual(params["language"], "zh-CN")
    }

    func testSearchReturnsCards() async throws {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: """
        [{"mediaType": "movie", "id": 1, "name": "A", "originalName": "A", "year": 2024,
          "poster": null, "backdrop": null, "overview": "", "rating": 7.0,
          "genreIDs": [28], "sources": 2}]
        """) }
        let cards = try await client.search(query: "A")
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards.first?.sources, 2)
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/v1/search")
    }

    func testPersonCatalogReturnsWorks() async throws {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: """
        {"items": [{"mediaType": "movie", "id": 1, "name": "A", "originalName": "A", "year": 2024,
                    "poster": null, "backdrop": null, "overview": "", "rating": 7.0, "genreIDs": [28]}],
         "people": [], "keywords": [], "page": 1, "totalPages": 1}
        """) }
        let result = try await client.personCatalog(id: 10)
        XCTAssertEqual(result.items.count, 1)
        XCTAssertEqual(result.items.first?.name, "A")
        XCTAssertEqual(query(of: StubURLProtocol.lastRequest?.url)["mode"], "person")
        XCTAssertEqual(query(of: StubURLProtocol.lastRequest?.url)["id"], "10")
    }

    func testPersonUnavailableMapsFrom400() async {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: #"{"error":"Person unavailable"}"#, status: 400) }
        do {
            _ = try await client.profile(id: 10)
            XCTFail("expected a throw")
        } catch let error as TMDBClientError {
            XCTAssertEqual(error, .personUnavailable)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        // Profiles come from the catalog search's profile mode: there is no
        // `/v1/profile` route on the Worker.
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/v1/catalog/search")
        XCTAssertEqual(query(of: StubURLProtocol.lastRequest?.url)["mode"], "profile")
        XCTAssertEqual(query(of: StubURLProtocol.lastRequest?.url)["id"], "10")
    }

    func testProfileLoadsThroughCatalogSearch() async throws {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: #"{"id":10,"name":"周星驰","profile":null,"biography":"","birthday":"1962-06-22","birthplace":"Hong Kong","department":"Acting","instagram":null,"works":[]}"#) }
        let profile = try await client.profile(id: 10)
        XCTAssertEqual(profile.name, "周星驰")
        XCTAssertEqual(profile.birthday, "1962-06-22")
        XCTAssertTrue(profile.works.isEmpty)
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/v1/catalog/search")
        XCTAssertEqual(query(of: StubURLProtocol.lastRequest?.url)["mode"], "profile")
        XCTAssertEqual(query(of: StubURLProtocol.lastRequest?.url)["id"], "10")
    }

    func testRateLimitedMapsFrom429() async {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: #"{"error":"Too many"}"#, status: 429) }
        do {
            _ = try await client.catalog(feed: "trending")
            XCTFail("expected a throw")
        } catch let error as TMDBClientError {
            XCTAssertEqual(error, .rateLimited)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testNotFoundMapsFrom404() async {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: #"{"error":"Not found"}"#, status: 404) }
        do {
            _ = try await client.details(type: .movie, id: 999)
            XCTFail("expected a throw")
        } catch let error as TMDBClientError {
            XCTAssertEqual(error, .notFound)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testUpstreamMapsFrom502() async {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: #"{"error":"TMDB unreachable"}"#, status: 502) }
        do {
            _ = try await client.details(type: .movie, id: 1)
            XCTFail("expected a throw")
        } catch let error as TMDBClientError {
            XCTAssertEqual(error, .upstream)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testMatchEventsStreamsProgressThenResult() async throws {
        let client = makeClient()
        let ndjson = """
        {"type":"progress","step":"search","turn":1,"query":"流浪地球","name":null,"year":2019,"season":null}
        {"type":"progress","step":"details","turn":2,"query":null,"name":"流浪地球","year":2019,"season":null}
        {"type":"result","status":"matched","match":{"mediaType":"movie","id":123,"season":null,"numbering":null,"offset":0,"confidence":0.92,"unmatched":""},"season":null,"numbering":null,"unmatched":"","candidates":[],"details":null,"cached":false}
        """
        StubURLProtocol.handler = { _ in Self.respond(json: ndjson) }
        var events: [TMDBMatchEvent] = []
        for try await event in client.matchEvents(TMDBMatchRequest(title: "流浪地球", year: "2019", type: .movie)) {
            events.append(event)
        }
        XCTAssertEqual(events.count, 3)
        guard case .result(let result) = events.last else {
            XCTFail("expected the last event to be a result")
            return
        }
        XCTAssertTrue(result.isMatched)
        XCTAssertEqual(result.match?.id, 123)
        // The client fills the request language from its own language.
        let body = try XCTUnwrap(StubURLProtocol.lastBody)
        let sent = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(sent["language"] as? String, "zh-CN")
        XCTAssertEqual(StubURLProtocol.lastRequest?.httpMethod, "POST")
    }

    func testLinkPostsAndAccepts204() async throws {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: "", status: 204) }
        let matchRequest = TMDBMatchRequest(title: "流浪地球", year: "2019", type: .movie)
        let context = TMDBLinkContext(request: matchRequest, sourceKey: "sub-1", sourceName: "某源", item: "vod-9")
        let card = try decode(TMDBCard.self, #"{"mediaType":"movie","id":123,"name":"流浪地球","originalName":"流浪地球","year":2019,"poster":null,"backdrop":null,"overview":"","rating":8.5,"genreIDs":null}"#)
        try await client.link(context.link(for: card, season: nil))
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/v1/link")
        XCTAssertEqual(StubURLProtocol.lastRequest?.httpMethod, "POST")
        let body = try XCTUnwrap(StubURLProtocol.lastBody)
        let posted = try JSONDecoder().decode(TMDBLinkRequest.self, from: body)
        XCTAssertEqual(posted.request.source?.key, "sub-1")
        XCTAssertEqual(posted.request.item, "vod-9")
        XCTAssertEqual(posted.id, 123)
    }

    /// `/v1/link` rejects a request without a source video, so the client
    /// refuses it before any network call.
    func testLinkWithoutSourceVideoThrowsBeforeRequest() async {
        let client = makeClient()
        StubURLProtocol.handler = { _ in Self.respond(json: "", status: 204) }
        let matchRequest = TMDBMatchRequest(title: "流浪地球", year: "2019", type: .movie)
        do {
            try await client.link(TMDBLinkRequest(request: matchRequest, mediaType: .movie, id: 123))
            XCTFail("expected a throw")
        } catch let error as TMDBClientError {
            XCTAssertEqual(error, .badRequest("A link needs the source video it corrects."))
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertNil(StubURLProtocol.lastRequest)
    }

    func testLinkContextBuildsLinkForCard() throws {
        let request = TMDBMatchRequest(title: "庆余年", year: "2019", type: .tv)
        let context = TMDBLinkContext(request: request, sourceKey: "sub-1", sourceName: "某源", item: "vod-9")
        let card = try decode(TMDBCard.self, #"{"mediaType":"tv","id":999,"name":"庆余年","originalName":"庆余年","year":2019,"poster":null,"backdrop":null,"overview":"","rating":8.5,"genreIDs":null}"#)
        let link = context.link(for: card, season: 2)
        XCTAssertEqual(link.request.source?.key, "sub-1")
        XCTAssertEqual(link.request.source?.name, "某源")
        XCTAssertEqual(link.request.item, "vod-9")
        XCTAssertEqual(link.mediaType, .tv)
        XCTAssertEqual(link.id, 999)
        XCTAssertEqual(link.season, 2)
        XCTAssertNil(context.link(for: card, season: nil).season)
    }

    /// The pick flow at the client level: link the picked title, then load its details.
    func testPickFlowLinksThenLoadsDetails() async throws {
        let client = makeClient()
        StubURLProtocol.handler = { request in
            if request.url?.path == "/v1/link" { return Self.respond(json: "", status: 204) }
            return Self.respond(json: Self.movieDetailsJSON)
        }
        let request = TMDBMatchRequest(title: "流浪地球", year: "2019", type: .movie)
        let context = TMDBLinkContext(request: request, sourceKey: "sub-1", sourceName: "某源", item: "vod-9")
        let card = try decode(TMDBCard.self, #"{"mediaType":"movie","id":123,"name":"流浪地球","originalName":"流浪地球","year":2019,"poster":null,"backdrop":null,"overview":"","rating":8.0,"genreIDs":null}"#)
        try await client.link(context.link(for: card, season: nil))
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/v1/link")
        let details = try await client.details(type: card.mediaType, id: card.id)
        XCTAssertEqual(details.id, 123)
        XCTAssertEqual(details.name, "流浪地球")
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/v1/details")
    }

    // MARK: - Base URL configuration

    func testDefaultBaseURLIsTheDeployedWorker() {
        XCTAssertEqual(TMDBConfiguration.defaultBaseURLString,
                       "https://haomovie.lauranthao.workers.dev")
        XCTAssertEqual(TMDBConfiguration.defaultBaseURL.absoluteString,
                       "https://haomovie.lauranthao.workers.dev")
    }

    func testBaseURLFallsBackWhenUnset() {
        UserDefaults.standard.removeObject(forKey: TMDBConfiguration.baseURLDefaultsKey)
        XCTAssertEqual(TMDBConfiguration.baseURL, TMDBConfiguration.defaultBaseURL)
    }

    func testBaseURLUsesStoredOverride() {
        UserDefaults.standard.set("https://custom.example", forKey: TMDBConfiguration.baseURLDefaultsKey)
        defer { UserDefaults.standard.removeObject(forKey: TMDBConfiguration.baseURLDefaultsKey) }
        XCTAssertEqual(TMDBConfiguration.baseURL.absoluteString, "https://custom.example")
    }

    func testBaseURLRejectsNonHTTPOverride() {
        UserDefaults.standard.set("ftp://custom.example", forKey: TMDBConfiguration.baseURLDefaultsKey)
        defer { UserDefaults.standard.removeObject(forKey: TMDBConfiguration.baseURLDefaultsKey) }
        XCTAssertEqual(TMDBConfiguration.baseURL, TMDBConfiguration.defaultBaseURL)
    }

    func testBaseURLRejectsGarbageOverride() {
        UserDefaults.standard.set("not a url", forKey: TMDBConfiguration.baseURLDefaultsKey)
        defer { UserDefaults.standard.removeObject(forKey: TMDBConfiguration.baseURLDefaultsKey) }
        XCTAssertEqual(TMDBConfiguration.baseURL, TMDBConfiguration.defaultBaseURL)
    }
}
