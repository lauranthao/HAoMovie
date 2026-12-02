import Foundation
import XCTest
@testable import HAoMovie

/// Regression tests for the live-stability leg (Phase 3 item 3): the L2
/// channel-list cache (`LivePlaylistCache`), the reopen rule
/// (`LiveReopen`), and the playlist repairs that keep AVPlayer from
/// stopping on a contradicting playlist (`LiveRepair.rewrite` /
/// `LiveRepair.steady`). No network: the cache writes to a temporary
/// directory, the rest is pure logic over fixed playlists.
final class LiveStabilityTests: XCTestCase {
    private var directory: URL!
    private var cache: LivePlaylistCache!

    override func setUp() async throws {
        try await super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appending(path: "LiveStabilityTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        cache = LivePlaylistCache(directory: directory)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        try await super.tearDown()
    }

    private func source(_ url: String) -> LiveSource {
        LiveSource(name: "Test", url: URL(string: url)!)
    }

    private func channel(_ name: String) -> Channel {
        Channel(name: name, group: "News", url: URL(string: "https://example.invalid/\(name).m3u8")!)
    }

    // MARK: - L2 channel-list cache

    func testCacheRoundTrip() async throws {
        let from = source("https://example.invalid/list.m3u")
        let initial = await cache.cached(for: from)
        XCTAssertNil(initial)
        let before = Date()
        await cache.save([channel("CCTV-1"), channel("CCTV-2")], guide: "https://example.invalid/epg.xml", for: from)
        let saved = await cache.cached(for: from)
        let entry = try XCTUnwrap(saved)
        XCTAssertEqual(entry.channels.map(\.name), ["CCTV-1", "CCTV-2"])
        XCTAssertEqual(entry.channels[0].group, "News")
        XCTAssertEqual(entry.guide, "https://example.invalid/epg.xml")
        XCTAssertGreaterThanOrEqual(entry.fetchedAt, before)
        XCTAssertLessThanOrEqual(entry.fetchedAt, Date())
    }

    func testCacheIsKeyedBySourceURL() async {
        let a = source("https://example.invalid/a.m3u")
        let b = source("https://example.invalid/b.m3u")
        await cache.save([channel("A")], guide: nil, for: a)
        let cachedB = await cache.cached(for: b)
        XCTAssertNil(cachedB)
        let cachedA = await cache.cached(for: a)
        XCTAssertEqual(cachedA?.channels.map(\.name), ["A"])
    }

    func testCacheOverwriteReplaces() async {
        let from = source("https://example.invalid/list.m3u")
        await cache.save([channel("Old")], guide: nil, for: from)
        await cache.save([channel("New")], guide: "https://example.invalid/epg.xml", for: from)
        let cached = await cache.cached(for: from)
        XCTAssertEqual(cached?.channels.map(\.name), ["New"])
        XCTAssertEqual(cached?.guide, "https://example.invalid/epg.xml")
    }

    func testCacheSurvivesANewInstance() async {
        let from = source("https://example.invalid/list.m3u")
        await cache.save([channel("CCTV-1")], guide: nil, for: from)
        let reopened = LivePlaylistCache(directory: directory)
        let reopenedEntry = await reopened.cached(for: from)
        XCTAssertEqual(reopenedEntry?.channels.map(\.name), ["CCTV-1"])
    }

    func testCorruptCacheFileReadsAsNil() async throws {
        let from = source("https://example.invalid/list.m3u")
        await cache.save([channel("CCTV-1")], guide: nil, for: from)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        try Data("not json".utf8).write(to: files[0], options: .atomic)
        let corrupt = await cache.cached(for: from)
        XCTAssertNil(corrupt)
    }

    // MARK: - LiveReopen

    func testReopenAfterPlayingAWhile() {
        var reopen = LiveReopen()
        // Any failure after 20 s of good play is the address running out: reopen.
        XCTAssertTrue(reopen.shouldReopen(after: nil, playedFor: .seconds(30)))
        XCTAssertTrue(reopen.shouldReopen(after: NSError(domain: "CoreMediaErrorDomain", code: -12312), playedFor: .seconds(21)))
        XCTAssertTrue(reopen.shouldReopen(after: NSError(domain: "NSURLErrorDomain", code: -1009), playedFor: .seconds(120)))
    }

    func testReopenContradictionOnce() {
        var reopen = LiveReopen()
        let contradiction = NSError(domain: "CoreMediaErrorDomain", code: -12312)
        XCTAssertTrue(reopen.shouldReopen(after: contradiction, playedFor: .seconds(5)))
        // A second contradiction in the same room is a room that can't play: show the error.
        XCTAssertFalse(reopen.shouldReopen(after: contradiction, playedFor: .seconds(5)))
    }

    func testNoReopenForEarlyOrdinaryFailure() {
        var reopen = LiveReopen()
        XCTAssertFalse(reopen.shouldReopen(after: NSError(domain: "NSURLErrorDomain", code: -1009), playedFor: .seconds(5)))
        XCTAssertFalse(reopen.shouldReopen(after: nil, playedFor: nil))
        XCTAssertFalse(reopen.shouldReopen(after: NSError(domain: "CoreMediaErrorDomain", code: -11800), playedFor: .seconds(5)))
    }

    func testContradictedDetection() {
        XCTAssertTrue(LiveReopen.contradicted(NSError(domain: "CoreMediaErrorDomain", code: -12312)))
        XCTAssertFalse(LiveReopen.contradicted(NSError(domain: "CoreMediaErrorDomain", code: -12313)))
        XCTAssertFalse(LiveReopen.contradicted(NSError(domain: "AVFoundationErrorDomain", code: -12312)))
        XCTAssertFalse(LiveReopen.contradicted(nil))
    }

    // MARK: - LiveRepair playlist fixes

    func testRewriteDropsLeadingDiscontinuityOnFirstSegment() {
        let origin = URL(string: "https://example.invalid/live/playlist.m3u8")!
        let text = """
            #EXTM3U
            #EXT-X-VERSION:3
            #EXT-X-TARGETDURATION:6
            #EXT-X-MEDIA-SEQUENCE:0
            #EXT-X-DISCONTINUITY
            #EXTINF:6.0,
            seg0.ts
            #EXTINF:6.0,
            seg1.ts
            """
        let rewritten = LiveRepair.rewrite(text, origin: origin)
        XCTAssertFalse(rewritten.contains("#EXT-X-DISCONTINUITY"))
        XCTAssertTrue(rewritten.contains("https://example.invalid/live/seg0.ts"))
        XCTAssertTrue(rewritten.contains("https://example.invalid/live/seg1.ts"))
    }

    func testRewriteKeepsDiscontinuityAfterTheStart() {
        let origin = URL(string: "https://example.invalid/live/playlist.m3u8")!
        let text = """
            #EXTM3U
            #EXT-X-MEDIA-SEQUENCE:42
            #EXT-X-DISCONTINUITY
            #EXTINF:6.0,
            seg42.ts
            """
        XCTAssertTrue(LiveRepair.rewrite(text, origin: origin).contains("#EXT-X-DISCONTINUITY"))
    }

    func testSteadyPinsSegmentAddressesAcrossReloads() {
        let playlist = "steady-test-\(UUID().uuidString)"
        let first = """
            #EXTM3U
            #EXT-X-MEDIA-SEQUENCE:100
            #EXTINF:6.0,
            https://cdn.example.invalid/a/seg100.ts?sign=one
            #EXTINF:6.0,
            https://cdn.example.invalid/a/seg101.ts?sign=one
            """
        let second = """
            #EXTM3U
            #EXT-X-MEDIA-SEQUENCE:100
            #EXTINF:6.0,
            https://cdn.example.invalid/b/seg100.ts?sign=two
            #EXTINF:6.0,
            https://cdn.example.invalid/b/seg101.ts?sign=two
            """
        // The first reload fixes the addresses; a re-signed reload keeps them.
        XCTAssertEqual(LiveRepair.steady(first, playlist: playlist), first)
        XCTAssertEqual(LiveRepair.steady(second, playlist: playlist), first)
    }

    func testSteadyResetsWhenTheStreamRestarts() {
        let playlist = "steady-restart-\(UUID().uuidString)"
        let first = """
            #EXTM3U
            #EXT-X-MEDIA-SEQUENCE:100
            #EXTINF:6.0,
            https://cdn.example.invalid/a/seg100.ts
            """
        let restarted = """
            #EXTM3U
            #EXT-X-MEDIA-SEQUENCE:0
            #EXTINF:6.0,
            https://cdn.example.invalid/a/seg0.ts
            """
        XCTAssertEqual(LiveRepair.steady(first, playlist: playlist), first)
        // A lower sequence is a new stream, not a contradiction: old pins go.
        XCTAssertEqual(LiveRepair.steady(restarted, playlist: playlist), restarted)
    }
}
