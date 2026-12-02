import Foundation
import XCTest
@testable import HAoMovie

/// Smoke tests for `SearchModel` (Sources/HAoMovie/TVCore/SearchModel.swift).
/// Runs real logic: eligibility, result recording, failure/retry marking, reset.
/// No network: every search below uses a subscription with no searchable sites,
/// so `run` returns before any source is asked.
///
/// Known limit, stated honestly: the 300-second cache (`cache: [String: Cached]`)
/// is `private` and is only filled when a real search completes over the network,
/// so a cache hit / 300s-expiry / per-key isolation assertion cannot be made
/// from this test target without a network round-trip. That coverage needs a
/// product seam (or integration coverage); see the final report.
@MainActor
final class SearchCacheTests: XCTestCase {
    private var origin: URL { URL(string: "https://example.invalid/sub.json")! }

    private func site(key: String, type: Int = 1, api: String = "https://example.invalid/api.php/provide/vod/",
                      raw: [String: JSONValue] = [:]) -> Site {
        Site(key: key, name: key, type: type, api: api, raw: raw)
    }

    /// A subscription with live playlists only and no searchable sites:
    /// `SearchModel.search` against it never asks any source.
    private func emptyConfig() throws -> Subscription {
        let json = """
        {"lives": [{"name": "Smoke Live", "url": "https://example.invalid/live.m3u8"}]}
        """
        return try Subscription.parse(Data(json.utf8), origin: origin)
    }

    private func pageWithVideos(ids: [String], pageCount: Int = 1) -> CatalogPage {
        let list: [JSONValue] = ids.map { id in
            .object(["vod_id": .string(id), "vod_name": .string("Video \(id)")])
        }
        return CatalogPage(json: ["list": .array(list), "pagecount": .number(Double(pageCount))], origin: origin)
    }

    func testEligibleKeepsOnlySearchableBrowsableSources() {
        let native = site(key: "native")
        let hidden = site(key: "hidden")
        let notSearchable = site(key: "no-search", raw: ["searchable": .number(0)])
        let jar = site(key: "jar", type: 3, api: "com.example.Plugin")
        let duplicate = site(key: "native")
        let eligible = SearchModel.eligible([native, hidden, notSearchable, jar, duplicate], jarURL: nil) { $0.key == "hidden" }
        XCTAssertEqual(eligible.map(\.key), ["native"])
    }

    func testVisibleDropsHiddenSources() {
        let first = site(key: "one")
        let second = site(key: "two")
        let results = [
            SearchSourceResult(site: first, page: nil, error: nil),
            SearchSourceResult(site: second, page: nil, error: nil),
        ]
        XCTAssertEqual(SearchModel.visible(results) { $0.key == "two" }.map(\.id), ["one"])
    }

    func testRecordCountsFailuresAndMatches() {
        let model = SearchModel()
        let good = site(key: "good")
        let bad = site(key: "bad")
        model.record(SearchSourceResult(site: good, page: pageWithVideos(ids: ["v1"], pageCount: 2), error: nil))
        model.record(SearchSourceResult(site: bad, page: nil, error: "boom"))
        XCTAssertEqual(model.completed, 2)
        XCTAssertEqual(model.failures.map(\.id), ["bad"])
        XCTAssertEqual(model.matches.map(\.id), ["good"])
        XCTAssertEqual(model.videoCount, 1)
    }

    func testRecordKeepsFirstAnswerPerSource() {
        let model = SearchModel()
        let source = site(key: "good")
        model.record(SearchSourceResult(site: source, page: pageWithVideos(ids: ["v1"]), error: nil))
        model.record(SearchSourceResult(site: source, page: pageWithVideos(ids: ["v2"]), error: nil))
        XCTAssertEqual(model.results.count, 1)
        XCTAssertEqual(model.videos(for: "good").map(\.id), ["v1"])
    }

    func testVideosDeduplicatesRepeatedIds() {
        let model = SearchModel()
        model.record(SearchSourceResult(site: site(key: "good"), page: pageWithVideos(ids: ["v1", "v1", "v2"]), error: nil))
        XCTAssertEqual(model.videos(for: "good").map(\.id), ["v1", "v2"])
    }

    func testCanLoadMoreFollowsPageCount() {
        let model = SearchModel()
        model.record(SearchSourceResult(site: site(key: "paged"), page: pageWithVideos(ids: ["v1"], pageCount: 2), error: nil))
        model.record(SearchSourceResult(site: site(key: "done"), page: pageWithVideos(ids: ["v2"], pageCount: 1), error: nil))
        XCTAssertTrue(model.canLoadMore("paged"))
        XCTAssertFalse(model.canLoadMore("done"))
        XCTAssertTrue(model.canLoadMore(nil))
    }

    func testSearchWithNoSourcesLeavesEmptyStateWithoutNetwork() throws {
        let model = SearchModel()
        let config = try emptyConfig()
        model.search("smoke", config: config)
        XCTAssertEqual(model.keyword, "smoke")
        XCTAssertEqual(model.total, 0)
        XCTAssertEqual(model.completed, 0)
        XCTAssertTrue(model.results.isEmpty)
        XCTAssertFalse(model.busy)
    }

    func testSearchIgnoresBlankQuery() throws {
        let model = SearchModel()
        let config = try emptyConfig()
        model.search("   ", config: config)
        XCTAssertEqual(model.keyword, "")
        XCTAssertFalse(model.busy)
    }

    func testRepeatedSearchWithNoSourcesReturnsSameEmptyState() throws {
        let model = SearchModel()
        let config = try emptyConfig()
        model.search("smoke", config: config)
        model.search("smoke", config: config)
        XCTAssertEqual(model.keyword, "smoke")
        XCTAssertEqual(model.total, 0)
        XCTAssertTrue(model.results.isEmpty)
        XCTAssertFalse(model.busy)
    }

    func testResumeWithRetryRemovesFailedResults() throws {
        let model = SearchModel()
        let config = try emptyConfig()
        model.search("smoke", config: config)
        model.record(SearchSourceResult(site: site(key: "bad"), page: nil, error: "boom"))
        model.record(SearchSourceResult(site: site(key: "good"), page: pageWithVideos(ids: ["v1"]), error: nil))
        XCTAssertEqual(model.completed, 2)
        model.resume(config: config, retryFailures: true)
        XCTAssertEqual(model.results.map(\.id), ["good"])
        XCTAssertEqual(model.completed, 1)
        XCTAssertTrue(model.failures.isEmpty)
        XCTAssertFalse(model.busy)
    }

    func testResumeWithoutRetryKeepsFailedResults() throws {
        let model = SearchModel()
        let config = try emptyConfig()
        model.search("smoke", config: config)
        model.record(SearchSourceResult(site: site(key: "bad"), page: nil, error: "boom"))
        model.resume(config: config)
        XCTAssertEqual(model.results.map(\.id), ["bad"])
    }

    func testSelectAndReset() throws {
        let model = SearchModel()
        let config = try emptyConfig()
        model.search("smoke", config: config)
        model.record(SearchSourceResult(site: site(key: "good"), page: pageWithVideos(ids: ["v1"]), error: nil))
        model.select("good")
        XCTAssertEqual(model.selectedSource, "good")
        model.reset()
        XCTAssertEqual(model.keyword, "")
        XCTAssertEqual(model.draft, "")
        XCTAssertTrue(model.results.isEmpty)
        XCTAssertEqual(model.completed, 0)
        XCTAssertEqual(model.total, 0)
        XCTAssertNil(model.selectedSource)
        XCTAssertFalse(model.busy)
    }

    func testStopClearsRunningState() {
        let model = SearchModel()
        model.record(SearchSourceResult(site: site(key: "good"), page: pageWithVideos(ids: ["v1"]), error: nil))
        model.stop()
        XCTAssertFalse(model.busy)
        XCTAssertTrue(model.activeSources.isEmpty)
        XCTAssertTrue(model.waitingSources.isEmpty)
    }
}
