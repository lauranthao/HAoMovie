import Foundation
import XCTest
@testable import HAoMovie

/// Smoke tests for `SourceHealth` (Sources/HAoMovie/TVCore/SourceHealth.swift).
/// Runs real logic against an in-memory instance (`init(file: nil)`, no disk writes).
/// No network.
@MainActor
final class SourceHealthTests: XCTestCase {
    private var origin: URL { URL(string: "https://example.invalid/sub.json")! }
    private var site: Site {
        Site(key: "smoke-source", name: "Smoke Source", type: 1,
             api: "https://example.invalid/api.php/provide/vod/", raw: [:])
    }
    private var failure: Error { NSError(domain: "SmokeTestDomain", code: 1, userInfo: nil) }

    private func health() -> SourceHealth { SourceHealth(file: nil) }

    func testUnknownSourceHasUnknownStatus() {
        let health = health()
        XCTAssertEqual(health.status(site, origin: origin), .unknown)
        XCTAssertFalse(health.paused(site, origin: origin))
        XCTAssertNil(health.pausedUntil(site, origin: origin))
        XCTAssertFalse(health.failedRepeatedly(site, origin: origin))
    }

    func testFirstFailureMarksUnstableButNotFailing() {
        let health = health()
        let now = Date()
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        XCTAssertEqual(health.status(site, origin: origin, now: now), .unstable)
        XCTAssertFalse(health.paused(site, origin: origin, now: now))
        XCTAssertFalse(health.failedRepeatedly(site, origin: origin))
    }

    func testSecondFailureStartsThirtyMinuteCooldown() {
        let health = health()
        let now = Date()
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        XCTAssertTrue(health.failedRepeatedly(site, origin: origin))
        XCTAssertEqual(health.status(site, origin: origin, now: now), .failing)
        XCTAssertTrue(health.paused(site, origin: origin, now: now))
        XCTAssertEqual(health.pausedUntil(site, origin: origin, now: now),
                       now.addingTimeInterval(SourceHealth.firstCooldown))
        XCTAssertEqual(SourceHealth.firstCooldown, 30 * 60)
    }

    func testCooldownDoublesOnEachFurtherFailure() {
        let now = Date()
        let key = SourceHealth.key(origin: origin, sourceKey: site.sourceKey)
        // Failures 2, 3, 4, 5 at the same moment: 30m, 60m, 120m, 240m.
        let fresh = health()
        for _ in 0..<2 { fresh.recordFailure(key: key, now: now) }
        XCTAssertEqual(fresh.pausedUntil(site, origin: origin, now: now), now.addingTimeInterval(30 * 60))
        fresh.recordFailure(key: key, now: now)
        XCTAssertEqual(fresh.pausedUntil(site, origin: origin, now: now), now.addingTimeInterval(60 * 60))
        fresh.recordFailure(key: key, now: now)
        XCTAssertEqual(fresh.pausedUntil(site, origin: origin, now: now), now.addingTimeInterval(120 * 60))
        fresh.recordFailure(key: key, now: now)
        XCTAssertEqual(fresh.pausedUntil(site, origin: origin, now: now), now.addingTimeInterval(240 * 60))
    }

    func testCooldownCapsAtSixHours() {
        let health = health()
        let now = Date()
        let key = SourceHealth.key(origin: origin, sourceKey: site.sourceKey)
        for _ in 0..<10 { health.recordFailure(key: key, now: now) }
        XCTAssertEqual(SourceHealth.longestCooldown, 6 * 3600)
        XCTAssertEqual(health.pausedUntil(site, origin: origin, now: now), now.addingTimeInterval(6 * 3600))
    }

    func testSourceRecoversAfterCooldownExpires() {
        let health = health()
        let now = Date()
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        XCTAssertTrue(health.paused(site, origin: origin, now: now))
        let later = now.addingTimeInterval(SourceHealth.firstCooldown + 1)
        XCTAssertFalse(health.paused(site, origin: origin, now: later))
        XCTAssertNil(health.pausedUntil(site, origin: origin, now: later))
        // Still failed lately, so unstable rather than healthy.
        XCTAssertEqual(health.status(site, origin: origin, now: later), .unstable)
    }

    func testSuccessClearsFailuresAndCooldown() {
        let health = health()
        let now = Date()
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        XCTAssertTrue(health.paused(site, origin: origin, now: now))
        health.record(site, origin: origin, seconds: 1, error: nil, now: now)
        XCTAssertFalse(health.paused(site, origin: origin, now: now))
        XCTAssertFalse(health.failedRepeatedly(site, origin: origin))
        XCTAssertEqual(health.status(site, origin: origin, now: now), .healthy)
    }

    func testSlowAnswersMarkUnstable() {
        let health = health()
        let now = Date()
        // First slow answer is capped at the 8s threshold, so it stays healthy;
        // a second slow answer smooths the average above 8s and marks unstable.
        XCTAssertEqual(SourceHealth.slowAnswer, 8)
        health.record(site, origin: origin, seconds: 20, error: nil, now: now)
        XCTAssertEqual(health.status(site, origin: origin, now: now), .healthy)
        health.record(site, origin: origin, seconds: 20, error: nil, now: now)
        XCTAssertEqual(health.status(site, origin: origin, now: now), .unstable)
    }

    func testCancellationDoesNotCountAsFailure() {
        let health = health()
        let now = Date()
        health.record(site, origin: origin, seconds: 1, error: CancellationError(), now: now)
        health.record(site, origin: origin, seconds: 1, error: URLError(.cancelled), now: now)
        XCTAssertEqual(health.status(site, origin: origin, now: now), .unknown)
        XCTAssertFalse(health.failedRepeatedly(site, origin: origin))
    }

    func testRecordExpiresAfterAWeek() {
        let health = health()
        let now = Date()
        health.record(site, origin: origin, seconds: 1, error: nil, now: now)
        XCTAssertEqual(health.status(site, origin: origin, now: now), .healthy)
        let later = now.addingTimeInterval(8 * 86400)
        XCTAssertEqual(health.status(site, origin: origin, now: later), .unknown)
    }

    func testMoveOriginCarriesCooldownToNewAddress() {
        let health = health()
        let now = Date()
        let newOrigin = URL(string: "https://example.invalid/sub-moved.json")!
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        health.record(site, origin: origin, seconds: 1, error: failure, now: now)
        XCTAssertTrue(health.paused(site, origin: origin, now: now))
        health.moveOrigin(from: origin, to: newOrigin)
        XCTAssertFalse(health.paused(site, origin: origin, now: now))
        XCTAssertTrue(health.paused(site, origin: newOrigin, now: now))
        XCTAssertEqual(health.pausedUntil(site, origin: newOrigin, now: now),
                       now.addingTimeInterval(SourceHealth.firstCooldown))
    }
}
