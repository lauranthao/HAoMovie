import Foundation
import XCTest
@testable import HAoMovie

/// Smoke tests for `DownloadTransfer` (Sources/HAoMovie/TVCore/DownloadTransfer.swift).
/// Runs real logic: `TransferPlan` encoding, 4MB chunk maths, HLS playlist
/// localisation, error classification, `PlanBox` / `WorkQueue`.
/// `plan.json` round-trips through a fresh temporary directory, cleaned up
/// afterwards. No network.
///
/// Known limit, stated honestly: the renewal cap ("at most 2 renewals" in
/// `Transfer.run`) and the full `renew` flow are `private` and only
/// reachable through a real download, so they cannot be invoked here. What
/// is asserted is everything those paths depend on: `TransferError.expired`
/// is not retriable (so renewal is the only way forward), the exact
/// predicates `renew` uses — same segment count + identical localised
/// playlist keeps progress, anything else starts over — evaluated through
/// the real `HLS.localize`, and the per-part pruning itself
/// (`Transfer.pruneRenewedParts`, directly testable) that keeps the
/// segments a renewal did not change. The cap itself is listed as pending
/// Bitrise/integration verification in the final report.
final class DownloadTransferTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appending(path: "haomovie-transfer-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    private func filePlan(length: Int64 = 10_000_000, done: Set<Int> = []) -> TransferPlan {
        TransferPlan(
            kind: .file,
            headers: ["User-Agent": "SmokeTest"],
            files: [TransferPlan.RemoteFile(urls: [URL(string: "https://example.invalid/media.mp4")!],
                                            name: "media.part", length: length, ranged: true, done: done)],
            fileExtension: "mp4")
    }

    private func mediaPlaylist(segmentTwo: String = "https://example.invalid/seg1.ts") -> String {
        """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:10
        #EXT-X-MEDIA-SEQUENCE:0
        #EXTINF:10.0,
        https://example.invalid/seg0.ts
        #EXTINF:10.0,
        \(segmentTwo)
        #EXT-X-ENDLIST
        """
    }

    func testChunkSizeIsFourMegabytes() {
        XCTAssertEqual(Transfer.chunk, 4 << 20)
        XCTAssertEqual(Transfer.chunk, 4_194_304)
        XCTAssertEqual(Transfer.connections, 4)
    }

    func testChunkCountAndRanges() {
        let file = filePlan().files[0]
        XCTAssertEqual(file.chunks, 3)
        XCTAssertEqual(file.range(0), 0...4_194_303)
        XCTAssertEqual(file.range(1), 4_194_304...8_388_607)
        XCTAssertEqual(file.range(2), 8_388_608...9_999_999)
    }

    func testChunkCountEdgeCases() {
        let exact = TransferPlan.RemoteFile(urls: [URL(string: "https://example.invalid/a.mp4")!],
                                            name: "media.part", length: 8_388_608, ranged: true)
        XCTAssertEqual(exact.chunks, 2)
        let unknown = TransferPlan.RemoteFile(urls: [URL(string: "https://example.invalid/a.mp4")!],
                                              name: "media.part", length: nil, ranged: false)
        XCTAssertEqual(unknown.chunks, 1)
        XCTAssertEqual(unknown.saved, 0)
    }

    func testSavedBytesCountFinishedRangesOnly() {
        let file = filePlan(done: [0, 2]).files[0]
        XCTAssertEqual(file.saved, 4_194_304 + 1_611_392)
        XCTAssertEqual(filePlan(done: []).files[0].saved, 0)
    }

    func testExpectedTotalIsNilForHLS() {
        XCTAssertEqual(filePlan().expected, 10_000_000)
        let hls = TransferPlan(kind: .hls, headers: [:], parts: [])
        XCTAssertNil(hls.expected)
        let unknownLength = TransferPlan(
            kind: .file, headers: [:],
            files: [TransferPlan.RemoteFile(urls: [URL(string: "https://example.invalid/a.mp4")!],
                                            name: "media.part", length: nil, ranged: false)])
        XCTAssertNil(unknownLength.expected)
    }

    func testPlanJsonRoundTripInTemporaryDirectory() throws {
        let plan = filePlan(done: [0, 2])
        let file = directory.appending(path: "plan.json")
        try JSONEncoder().encode(plan).write(to: file, options: .atomic)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        let decoded = try JSONDecoder().decode(TransferPlan.self, from: Data(contentsOf: file))
        XCTAssertEqual(decoded.kind.rawValue, "file")
        XCTAssertEqual(decoded.headers, ["User-Agent": "SmokeTest"])
        XCTAssertEqual(decoded.files.count, 1)
        XCTAssertEqual(decoded.files[0].urls, [URL(string: "https://example.invalid/media.mp4")!])
        XCTAssertEqual(decoded.files[0].name, "media.part")
        XCTAssertEqual(decoded.files[0].length, 10_000_000)
        XCTAssertTrue(decoded.files[0].ranged)
        XCTAssertEqual(decoded.files[0].done, [0, 2])
        XCTAssertEqual(decoded.files[0].chunks, 3)
        XCTAssertEqual(decoded.fileExtension, "mp4")
        // Encoding the decoded plan again reproduces the same document.
        let reencoded = try JSONEncoder().encode(decoded)
        let decodedAgain = try JSONDecoder().decode(TransferPlan.self, from: reencoded)
        XCTAssertEqual(decodedAgain.files[0].done, [0, 2])
    }

    func testHLSPlanRoundTrip() throws {
        let local = try HLS.localize(mediaPlaylist(), base: URL(string: "https://example.invalid/")!)
        let plan = TransferPlan(kind: .hls, headers: [:], parts: local.parts, playlist: local.playlist)
        let file = directory.appending(path: "plan.json")
        try JSONEncoder().encode(plan).write(to: file, options: .atomic)
        let decoded = try JSONDecoder().decode(TransferPlan.self, from: Data(contentsOf: file))
        XCTAssertEqual(decoded.kind.rawValue, "hls")
        XCTAssertEqual(decoded.parts.count, 2)
        XCTAssertEqual(decoded.parts.map(\.name), ["parts/00000.ts", "parts/00001.ts"])
        XCTAssertEqual(decoded.playlist, local.playlist)
    }

    func testHLSLocalizeNamesSegmentsAndKeepsPlaylist() throws {
        let local = try HLS.localize(mediaPlaylist(), base: URL(string: "https://example.invalid/")!)
        XCTAssertEqual(local.parts.count, 2)
        XCTAssertEqual(local.parts[0].url, URL(string: "https://example.invalid/seg0.ts"))
        XCTAssertEqual(local.parts[1].url, URL(string: "https://example.invalid/seg1.ts"))
        XCTAssertTrue(local.parts.allSatisfy(\.transportStream))
        XCTAssertTrue(local.playlist.contains("parts/00000.ts"))
        XCTAssertTrue(local.playlist.contains("parts/00001.ts"))
        XCTAssertTrue(local.playlist.contains("#EXT-X-ENDLIST"))
    }

    func testHLSLocalizeRejectsLivePlaylistWithoutEndList() {
        let live = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXTINF:10.0,
        https://example.invalid/live0.ts
        """
        XCTAssertThrowsError(try HLS.localize(live, base: URL(string: "https://example.invalid/")!)) { error in
            XCTAssertEqual(error as? TransferError, .live)
        }
    }

    func testHLSVariantsPickHighestBandwidth() {
        let master = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360
        https://example.invalid/low.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720
        https://example.invalid/high.m3u8
        """
        let variants = HLS.variants(master, base: URL(string: "https://example.invalid/")!)
        XCTAssertEqual(variants.count, 2)
        let best = variants.max { $0.bandwidth < $1.bandwidth }
        XCTAssertEqual(best?.bandwidth, 2_500_000)
        XCTAssertEqual(best?.height, 720)
        XCTAssertEqual(best?.url, URL(string: "https://example.invalid/high.m3u8"))
    }

    func testRenewKeepPredicateSamePlaylistSameSegments() throws {
        let base = URL(string: "https://example.invalid/")!
        let first = try HLS.localize(mediaPlaylist(), base: base)
        let second = try HLS.localize(mediaPlaylist(), base: base)
        // `renew` keeps progress exactly when these two hold.
        XCTAssertEqual(first.parts.count, second.parts.count)
        XCTAssertEqual(first.playlist, second.playlist)
        XCTAssertEqual(first.parts.map(\.name), second.parts.map(\.name))
    }

    func testRenewRestartPredicateChangedSegmentTable() throws {
        let base = URL(string: "https://example.invalid/")!
        let old = try HLS.localize(mediaPlaylist(), base: base)
        let changed = try HLS.localize(mediaPlaylist(segmentTwo: "https://example.invalid/seg1-new.ts"), base: base)
        XCTAssertEqual(old.parts.count, changed.parts.count)
        // localize() strips remote URLs to local names, so the playlist text
        // itself cannot see the change — renew must compare the URL table.
        XCTAssertEqual(old.playlist, changed.playlist)
        XCTAssertNotEqual(old.parts.map(\.url), changed.parts.map(\.url))
        XCTAssertNotEqual(old.parts[1].url, changed.parts[1].url)
    }

    func testRenewPruneKeepsUnchangedSegments() throws {
        let parts = directory.appending(path: "parts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        func part(_ url: String, _ name: String, range: ClosedRange<Int64>? = nil) -> TransferPlan.Part {
            TransferPlan.Part(url: URL(string: url)!, range: range, name: name, transportStream: true)
        }
        let old = TransferPlan(kind: .hls, headers: [:], parts: [
            part("https://example.invalid/seg0.ts", "parts/00000.ts"),
            part("https://example.invalid/seg1.ts", "parts/00001.ts"),
            part("https://example.invalid/seg2.ts", "parts/00002.ts"),
        ])
        for name in ["00000.ts", "00001.ts", "00002.ts"] {
            try Data("segment".utf8).write(to: parts.appending(path: name), options: .atomic)
        }
        // Only the middle segment's address changed (a re-signed URL).
        let renewed = TransferPlan(kind: .hls, headers: [:], parts: [
            part("https://example.invalid/seg0.ts", "parts/00000.ts"),
            part("https://example.invalid/seg1-new.ts", "parts/00001.ts"),
            part("https://example.invalid/seg2.ts", "parts/00002.ts"),
        ])
        Transfer.pruneRenewedParts(renewed, old: old, in: directory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: parts.appending(path: "00000.ts").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: parts.appending(path: "00001.ts").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: parts.appending(path: "00002.ts").path))
    }

    func testRenewPruneDropsRemovedSegments() throws {
        let parts = directory.appending(path: "parts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        func part(_ url: String, _ name: String) -> TransferPlan.Part {
            TransferPlan.Part(url: URL(string: url)!, range: nil, name: name, transportStream: true)
        }
        let old = TransferPlan(kind: .hls, headers: [:], parts: [
            part("https://example.invalid/seg0.ts", "parts/00000.ts"),
            part("https://example.invalid/seg1.ts", "parts/00001.ts"),
            part("https://example.invalid/seg2.ts", "parts/00002.ts"),
        ])
        for name in ["00000.ts", "00001.ts", "00002.ts"] {
            try Data("segment".utf8).write(to: parts.appending(path: name), options: .atomic)
        }
        // The new table is shorter: the third segment is gone.
        let renewed = TransferPlan(kind: .hls, headers: [:], parts: [
            part("https://example.invalid/seg0.ts", "parts/00000.ts"),
            part("https://example.invalid/seg1.ts", "parts/00001.ts"),
        ])
        Transfer.pruneRenewedParts(renewed, old: old, in: directory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: parts.appending(path: "00000.ts").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: parts.appending(path: "00001.ts").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: parts.appending(path: "00002.ts").path))
    }

    func testRenewPruneRefetchesChangedRangeAndKey() throws {
        let parts = directory.appending(path: "parts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        let old = TransferPlan(kind: .hls, headers: [:], parts: [
            TransferPlan.Part(url: URL(string: "https://example.invalid/seg0.ts")!, range: 0...999, name: "parts/00000.ts", transportStream: true),
            TransferPlan.Part(url: URL(string: "https://example.invalid/key")!, range: nil, name: "parts/key-0.key", transportStream: false),
            TransferPlan.Part(url: URL(string: "https://example.invalid/seg1.ts")!, range: nil, name: "parts/00001.ts", transportStream: true),
        ])
        for name in ["00000.ts", "key-0.key", "00001.ts"] {
            try Data("segment".utf8).write(to: parts.appending(path: name), options: .atomic)
        }
        // Same segment URL but a different byte range, and a rotated key.
        let renewed = TransferPlan(kind: .hls, headers: [:], parts: [
            TransferPlan.Part(url: URL(string: "https://example.invalid/seg0.ts")!, range: 1000...1999, name: "parts/00000.ts", transportStream: true),
            TransferPlan.Part(url: URL(string: "https://example.invalid/key2")!, range: nil, name: "parts/key-0.key", transportStream: false),
            TransferPlan.Part(url: URL(string: "https://example.invalid/seg1.ts")!, range: nil, name: "parts/00001.ts", transportStream: true),
        ])
        Transfer.pruneRenewedParts(renewed, old: old, in: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: parts.appending(path: "00000.ts").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: parts.appending(path: "key-0.key").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: parts.appending(path: "00001.ts").path))
    }

    func testRenewPruneHandlesLongerTable() throws {
        let parts = directory.appending(path: "parts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        func part(_ url: String, _ name: String) -> TransferPlan.Part {
            TransferPlan.Part(url: URL(string: url)!, range: nil, name: name, transportStream: true)
        }
        let old = TransferPlan(kind: .hls, headers: [:], parts: [
            part("https://example.invalid/seg0.ts", "parts/00000.ts"),
        ])
        try Data("segment".utf8).write(to: parts.appending(path: "00000.ts"), options: .atomic)
        let renewed = TransferPlan(kind: .hls, headers: [:], parts: [
            part("https://example.invalid/seg0.ts", "parts/00000.ts"),
            part("https://example.invalid/seg1.ts", "parts/00001.ts"),
        ])
        Transfer.pruneRenewedParts(renewed, old: old, in: directory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: parts.appending(path: "00000.ts").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: parts.appending(path: "00001.ts").path))
    }

    func testExpiredLinkIsNotRetriableSoRenewalIsTheOnlyWay() {
        XCTAssertFalse(TransferError.expired(404).retriable)
        XCTAssertFalse(TransferError.expired(410).retriable)
        XCTAssertFalse(TransferError.http(404).retriable)
        XCTAssertFalse(TransferError.live.retriable)
        XCTAssertFalse(TransferError.rangeLost.retriable)
    }

    func testRetriableErrors() {
        XCTAssertTrue(TransferError.http(429).retriable)
        XCTAssertTrue(TransferError.http(500).retriable)
        XCTAssertTrue(TransferError.http(503).retriable)
        XCTAssertTrue(TransferError.http(0).retriable)
        XCTAssertTrue(TransferError.incomplete.retriable)
    }

    func testIsPlaylistDetection() {
        XCTAssertTrue(Transfer.isPlaylist(Data("#EXTM3U\n#EXT-X-VERSION:3\n".utf8)))
        XCTAssertTrue(Transfer.isPlaylist(Data("\u{FEFF}#EXTM3U\n".utf8)))
        XCTAssertFalse(Transfer.isPlaylist(Data("not a playlist".utf8)))
        XCTAssertFalse(Transfer.isPlaylist(Data()))
    }

    func testFileExtensionFromMagicBytes() {
        let base = URL(string: "https://example.invalid/video")!
        let mp4Head = Data([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D])
        XCTAssertEqual(Transfer.fileExtension(base, mime: "video/mp4", head: mp4Head), "mp4")
        let movHead = Data([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x71, 0x74, 0x20, 0x20])
        XCTAssertEqual(Transfer.fileExtension(base, mime: "video/mp4", head: movHead), "mov")
        XCTAssertEqual(Transfer.fileExtension(base, mime: "audio/mpeg", head: Data("ID3".utf8)), "mp3")
        XCTAssertEqual(Transfer.fileExtension(base, mime: "audio/flac", head: Data("fLaC".utf8)), "flac")
        XCTAssertEqual(Transfer.fileExtension(base, mime: "audio/mpeg", head: Data()), "mp3")
        XCTAssertEqual(Transfer.fileExtension(base, mime: "application/octet-stream", head: Data()), "mp4")
    }

    func testPlanBoxMarksResetsAndMarksWhole() {
        let file = directory.appending(path: "plan.json")
        let box = PlanBox(filePlan(), file: file)
        XCTAssertTrue(box.plan.files[0].done.isEmpty)
        box.mark(0, chunk: 1)
        XCTAssertEqual(box.plan.files[0].done, [1])
        box.mark(0, chunk: 2)
        XCTAssertEqual(box.plan.files[0].done, [1, 2])
        box.reset(0)
        XCTAssertTrue(box.plan.files[0].done.isEmpty)
        box.markWhole(0)
        XCTAssertEqual(box.plan.files[0].done, [0])
    }

    func testWorkQueueAdvancesToPlayerPosition() {
        let queue = WorkQueue([1, 2, 3, 4, 5])
        XCTAssertEqual(queue.next(), 1)
        queue.advance(to: 4, by: { $0 })
        XCTAssertEqual(queue.next(), 4)
        XCTAssertEqual(queue.next(), 5)
        XCTAssertEqual(queue.next(), 2)
        XCTAssertEqual(queue.next(), 3)
        XCTAssertNil(queue.next())
    }
}
