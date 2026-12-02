import Foundation
import XCTest
@testable import HAoMovie

/// Smoke tests for subscription import, merge and enable/disable
/// (Sources/HAoMovie/TVCore/SubscriptionDocument.swift,
/// SubscriptionMerge.swift, Models.swift `Subscription.parse`,
/// Sources/HAoMovie/App/Store.swift `searchVideos` history).
/// Fixtures are invented documents in the real TVBox JSON shape, fed to the
/// real parser. No network: nothing here fetches a subscription.
final class SubscriptionTests: XCTestCase {
    private var originA: URL { URL(string: "https://example.invalid/a.json")! }
    private var originB: URL { URL(string: "https://example.invalid/b.json")! }

    private var fixtureJSON: String {
        """
        {
          "sites": [
            {"key": "smoke-one", "name": "Smoke One", "type": 1, "api": "https://example.invalid/api.php/provide/vod/"},
            {"key": "smoke-two", "name": "Smoke Two", "type": 1, "api": "https://example.invalid/other/api.php/provide/vod/", "searchable": 1}
          ],
          "lives": [
            {"name": "Smoke Live", "url": "https://example.invalid/live.m3u8"}
          ],
          "parses": [
            {"name": "Smoke Parse", "url": "https://example.invalid/parse?url="}
          ]
        }
        """
    }

    private func livesOnlyJSON() -> String {
        """
        {"lives": [{"name": "Smoke Live", "url": "https://example.invalid/live.m3u8"}]}
        """
    }

    func testParseRealShapedTVBoxDocument() throws {
        let subscription = try Subscription.parse(Data(fixtureJSON.utf8), origin: originA)
        XCTAssertEqual(subscription.origin, originA)
        XCTAssertEqual(subscription.sites.count, 2)
        XCTAssertEqual(subscription.sites.map(\.key), ["smoke-one", "smoke-two"])
        XCTAssertEqual(subscription.sites[0].name, "Smoke One")
        XCTAssertEqual(subscription.sites[0].api, "https://example.invalid/api.php/provide/vod/")
        XCTAssertEqual(subscription.sites.map(\.type), [1, 1])
        XCTAssertEqual(subscription.lives.count, 1)
        XCTAssertEqual(subscription.lives[0].name, "Smoke Live")
        XCTAssertEqual(subscription.lives[0].url, URL(string: "https://example.invalid/live.m3u8"))
    }

    func testParseDropsSitesWithoutKeyApiOrType() throws {
        let json = """
        {
          "sites": [
            {"key": "good", "name": "Good", "type": 1, "api": "https://example.invalid/api/"},
            {"name": "No Key", "type": 1, "api": "https://example.invalid/api/"},
            {"key": "no-api", "name": "No API", "type": 1},
            {"key": "dup", "name": "Dup One", "type": 1, "api": "https://example.invalid/api/"},
            {"key": "dup", "name": "Dup Two", "type": 1, "api": "https://example.invalid/api/"}
          ]
        }
        """
        let subscription = try Subscription.parse(Data(json.utf8), origin: originA)
        XCTAssertEqual(subscription.sites.map(\.key), ["good", "dup"])
    }

    func testParseRejectsDirectoryDocument() {
        let json = """
        {"urls": [{"name": "Some Sub", "url": "https://example.invalid/other.json"}]}
        """
        XCTAssertThrowsError(try Subscription.parse(Data(json.utf8), origin: originA))
    }

    func testParseRejectsEmptyDocument() {
        XCTAssertThrowsError(try Subscription.parse(Data("{}".utf8), origin: originA))
    }

    func testParseAcceptsBareLivePlaylist() throws {
        let playlist = "#EXTM3U\n#EXTINF:-1,Smoke Channel\nhttps://example.invalid/channel.m3u8\n"
        let subscription = try Subscription.parse(Data(playlist.utf8), origin: originA)
        XCTAssertTrue(subscription.sites.isEmpty)
        XCTAssertEqual(subscription.lives.count, 1)
    }

    func testDirectoryListsUrlsAndStoreHouseWithoutRepeats() throws {
        let json = """
        {
          "urls": [
            {"name": "First", "url": "https://example.invalid/one.json"},
            {"name": "First Again", "url": "https://example.invalid/one.json"}
          ],
          "storeHouse": [
            {"sourceName": "Second", "sourceUrl": "https://example.invalid/two.json"}
          ]
        }
        """
        let entries = try XCTUnwrap(Subscription.directory(Data(json.utf8), origin: originA))
        XCTAssertEqual(entries.map(\.address),
                       ["https://example.invalid/one.json", "https://example.invalid/two.json"])
        XCTAssertTrue(entries.allSatisfy { $0.enabled == false })
    }

    func testMergeDeduplicatesSameSourceAcrossSubscriptions() throws {
        let first = try Subscription.parse(Data(fixtureJSON.utf8), origin: originA)
        let second = try Subscription.parse(Data(fixtureJSON.utf8), origin: originB)
        let merged = try XCTUnwrap(Subscription.merge([first, second]))
        // Same api + type in both subscriptions is one source, kept once.
        XCTAssertEqual(merged.sites.count, 2)
        XCTAssertEqual(merged.sites.map(\.key), ["smoke-one", "smoke-two"])
        XCTAssertEqual(merged.lives.count, 1)
        // Each kept source still resolves against its own subscription.
        XCTAssertEqual(merged.sites[0].origin(or: originB), originA)
    }

    func testMergeKeepsDifferentSourcesAndRenamesKeyClash() throws {
        let firstJSON = """
        {"sites": [{"key": "dup", "name": "First Dup", "type": 1, "api": "https://example.invalid/first/api/"}]}
        """
        let secondJSON = """
        {"sites": [{"key": "dup", "name": "Second Dup", "type": 1, "api": "https://example.invalid/second/api/"}]}
        """
        let first = try Subscription.parse(Data(firstJSON.utf8), origin: originA)
        let second = try Subscription.parse(Data(secondJSON.utf8), origin: originB)
        let merged = try XCTUnwrap(Subscription.merge([first, second]))
        XCTAssertEqual(merged.sites.count, 2)
        XCTAssertEqual(merged.sites[0].key, "dup")
        // The later source keeps its original key as `sourceKey` under a renamed key.
        XCTAssertEqual(merged.sites[1].key, "dup@" + second.tag)
        XCTAssertEqual(merged.sites[1].sourceKey, "dup")
        XCTAssertEqual(merged.sites[1].origin(or: originA), originB)
    }

    func testMergeOfNoSubscriptionsIsNil() {
        XCTAssertNil(Subscription.merge([]))
    }

    func testSubscriptionEntryToggleAndIdentity() {
        var entry = SubscriptionEntry(address: "https://example.invalid/a.json", name: "Smoke", enabled: true)
        XCTAssertEqual(entry.id, entry.address)
        XCTAssertEqual(entry.title, "Smoke")
        entry.enabled = false
        XCTAssertFalse(entry.enabled)
        entry.enabled = true
        XCTAssertTrue(entry.enabled)
        // The cache file name is stable per address and differs per address.
        let other = SubscriptionEntry(address: "https://example.invalid/b.json")
        XCTAssertEqual(entry.cacheName, SubscriptionEntry(address: entry.address).cacheName)
        XCTAssertNotEqual(entry.cacheName, other.cacheName)
        XCTAssertTrue(entry.cacheName.hasSuffix(".json"))
    }

    func testSubscriptionEntryTitleFallsBackToAddress() {
        let entry = SubscriptionEntry(address: "https://example.invalid/some-sub.json")
        XCTAssertTrue(entry.title.contains("some-sub.json"))
    }
}

/// Search-history behaviour lives in `Store.searchVideos`
/// (Store.swift: history is `[keyword] + old`, de-duplicated, capped at 12).
/// These tests drive the real `Store` with an isolated `UserDefaults` suite
/// and a lives-only subscription, so `searchVideos` never asks any source.
@MainActor
final class SearchHistoryTests: XCTestCase {
    private func makeStore() throws -> (Store, UserDefaults, String) {
        let suiteName = "com.haomovie.smoke.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.set(true, forKey: "qaIsolatedData")
        let store = Store(defaults: defaults)
        let json = """
        {"lives": [{"name": "Smoke Live", "url": "https://example.invalid/live.m3u8"}]}
        """
        store.subscription = try Subscription.parse(
            Data(json.utf8), origin: URL(string: "https://example.invalid/sub.json")!)
        return (store, defaults, suiteName)
    }

    private func history(in defaults: UserDefaults) throws -> [String] {
        let data = try XCTUnwrap(defaults.data(forKey: "videoSearchHistory"))
        return try JSONDecoder().decode([String].self, from: data)
    }

    func testSearchHistoryCapsAtTwelve() throws {
        let (store, defaults, suiteName) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        for index in 0..<14 { store.searchVideos("keyword-\(index)") }
        let saved = try history(in: defaults)
        XCTAssertEqual(saved.count, 12)
        XCTAssertEqual(saved.first, "keyword-13")
        XCTAssertEqual(saved.last, "keyword-2")
        XCTAssertEqual(saved, (2..<14).reversed().map { "keyword-\($0)" })
    }

    func testSearchHistoryMovesRepeatToFrontWithoutGrowing() throws {
        let (store, defaults, suiteName) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        store.searchVideos("alpha")
        store.searchVideos("beta")
        store.searchVideos("alpha")
        XCTAssertEqual(try history(in: defaults), ["alpha", "beta"])
    }

    func testSearchHistoryIgnoresBlankQuery() throws {
        let (store, defaults, suiteName) = try makeStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        store.searchVideos("   ")
        XCTAssertNil(defaults.data(forKey: "videoSearchHistory"))
    }
}
