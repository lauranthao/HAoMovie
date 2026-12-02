import Foundation
import XCTest
@testable import HAoMovie

/// Smoke tests for `PlaybackHistory` / `PlaybackHistoryEntry`
/// (Sources/HAoMovie/TVCore/PlaybackHistory.swift).
/// Runs real logic against a history rooted at a fresh temporary file, so the
/// app's real history is untouched. No network.
///
/// Note on the "10-second resume tolerance": the 10s figure in the product is
/// the seek tolerance in `PlaybackView.restorePositionIfNeeded`
/// ("Up to 10 s early, at the keyframe before the saved place",
/// `toleranceBefore: CMTime(seconds: 10, ...)`), which needs a real AVPlayer
/// item and cannot run in a unit test. What is testable here is the pure
/// input to that seek — `PlaybackHistoryEntry.resumeTarget` — plus the
/// record / de-duplication / completion rules. The 10s seek itself is listed
/// as pending real-device verification in the final report.
@MainActor
final class PlaybackHistoryTests: XCTestCase {
    private var directory: URL!
    private var history: PlaybackHistory!
    private var defaults: UserDefaults!

    private var origin: URL { URL(string: "https://example.invalid/sub.json")! }

    private func context(videoID: String = "video-1", episodeID: String = "ep-1",
                         episodeName: String = "Episode 1") -> PlaybackHistoryContext {
        PlaybackHistoryContext(origin: origin, sourceKey: "smoke-source", sourceName: "Smoke Source",
                               videoID: videoID, videoName: "Smoke Video",
                               episodeID: episodeID, episodeName: episodeName, episodeFlag: "line-a")
    }

    private func episode(id: String = "ep-1", name: String = "Episode 1") -> Episode {
        Episode(id: id, name: name, address: "https://example.invalid/ep1.m3u8", flag: "line-a", videoID: "video-1")
    }

    override func setUp() async throws {
        try await super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appending(path: "haomovie-history-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defaults = try XCTUnwrap(UserDefaults(suiteName: "com.haomovie.smoke.\(UUID().uuidString)"))
        history = PlaybackHistory(file: directory.appending(path: "playback-history-v1.json"),
                                  defaults: defaults)
    }

    override func tearDown() async throws {
        if let history { _ = await history.flushPersistence() }
        if let directory { try? FileManager.default.removeItem(at: directory) }
        try await super.tearDown()
    }

    func testPositionUnderOneSecondIsNotRecorded() {
        history.record(context(), position: 0.5, duration: 3600)
        XCTAssertTrue(history.entries.isEmpty)
        history.record(context(), position: 0.99, duration: 3600)
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testPositionAtLeastOneSecondIsRecorded() {
        history.record(context(), position: 1, duration: 3600)
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries[0].position, 1)
        XCTAssertEqual(history.entries[0].duration, 3600)
    }

    func testSmallMoveUnderQuarterSecondIsDeduplicated() {
        history.record(context(), position: 120, duration: 3600)
        XCTAssertEqual(history.entries.count, 1)
        history.record(context(), position: 120.1, duration: 3600)
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries[0].position, 120)
    }

    func testLargerMoveUpdatesPosition() {
        history.record(context(), position: 120, duration: 3600)
        history.record(context(), position: 120.5, duration: 3600)
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries[0].position, 120.5)
    }

    func testNewestEntryComesFirst() {
        history.record(context(videoID: "video-1"), position: 10, duration: 3600)
        history.record(context(videoID: "video-2"), position: 20, duration: 3600)
        XCTAssertEqual(history.entries.map(\.context.videoID), ["video-2", "video-1"])
    }

    func testCompletedEntryResumesFromZero() {
        let entry = PlaybackHistoryEntry(context: context(), position: 3599.5, duration: 3600, updatedAt: Date())
        XCTAssertTrue(entry.completed)
        XCTAssertEqual(entry.resumePosition, 0)
        XCTAssertNil(entry.resumePosition(for: episode()))
    }

    func testResumePositionForMatchingEpisode() {
        let entry = PlaybackHistoryEntry(context: context(), position: 120, duration: 3600, updatedAt: Date())
        XCTAssertEqual(entry.resumePosition(for: episode()), 120)
        XCTAssertNil(entry.resumePosition(for: episode(id: "ep-2", name: "Episode 2")))
    }

    func testResumePositionNeedsMoreThanOneSecond() {
        let entry = PlaybackHistoryEntry(context: context(), position: 1, duration: 3600, updatedAt: Date())
        XCTAssertNil(entry.resumePosition(for: episode()))
    }

    func testResumeTargetClampsToJustBeforeTheEnd() {
        XCTAssertEqual(PlaybackHistoryEntry.resumeTarget(120, duration: 3600), 120)
        XCTAssertEqual(PlaybackHistoryEntry.resumeTarget(3599.9, duration: 3600), 3599.75)
        XCTAssertEqual(PlaybackHistoryEntry.resumeTarget(4000, duration: 3600), 3599.75)
        XCTAssertEqual(PlaybackHistoryEntry.resumeTarget(0, duration: 3600), 0)
    }

    func testResumeTargetRejectsInvalidInput() {
        XCTAssertNil(PlaybackHistoryEntry.resumeTarget(10, duration: 0))
        XCTAssertNil(PlaybackHistoryEntry.resumeTarget(-5, duration: 3600))
        XCTAssertNil(PlaybackHistoryEntry.resumeTarget(.nan, duration: 3600))
        XCTAssertNil(PlaybackHistoryEntry.resumeTarget(10, duration: .infinity))
    }

    func testRemoveAndClear() {
        history.record(context(videoID: "video-1"), position: 10, duration: 3600)
        history.record(context(videoID: "video-2"), position: 20, duration: 3600)
        history.remove(history.entries[0].id)
        XCTAssertEqual(history.entries.count, 1)
        history.clear()
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testAdoptCapsAtTwoHundredEntriesNewestFirst() {
        let now = Date()
        let entries = (0..<201).map { index in
            PlaybackHistoryEntry(context: context(videoID: "video-\(index)"), position: 10, duration: 3600,
                                 updatedAt: now.addingTimeInterval(Double(index)))
        }
        history.adopt(entries)
        XCTAssertEqual(history.entries.count, PlaybackHistory.limit)
        XCTAssertEqual(PlaybackHistory.limit, 200)
        XCTAssertEqual(history.entries[0].context.videoID, "video-200")
        XCTAssertFalse(history.entries.contains { $0.context.videoID == "video-0" })
    }

    func testHistoryRoundTripsThroughItsFile() async throws {
        history.record(context(), position: 120, duration: 3600)
        let flushed = await history.flushPersistence()
        XCTAssertTrue(flushed)
        let data = try Data(contentsOf: directory.appending(path: "playback-history-v1.json"))
        let decoded = try JSONDecoder().decode([PlaybackHistoryEntry].self, from: data)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].position, 120)
        // A fresh instance over the same file reads the entry back.
        let reopened = PlaybackHistory(file: directory.appending(path: "playback-history-v1.json"),
                                       defaults: defaults)
        XCTAssertEqual(reopened.entries.count, 1)
        XCTAssertEqual(reopened.entries[0].position, 120)
    }

    func testMoveOriginMovesEntriesToNewAddress() {
        history.record(context(), position: 120, duration: 3600)
        let newOrigin = URL(string: "https://example.invalid/sub-moved.json")!
        history.moveOrigin(from: origin, to: newOrigin)
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries[0].context.origin, newOrigin)
    }
}
