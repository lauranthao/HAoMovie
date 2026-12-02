import Foundation
import XCTest
@testable import HAoMovie

/// Smoke tests for the layered retry ladder
/// (Sources/HAoMovie/App/PlaybackView.swift, type `PlaybackSession`: `retryLive` / `tryNextLine` /
/// `retryRange` / `retryThroughProxy` / `rescueLink`, and
/// Sources/HAoMovie/TVCore/PlaybackRescue.swift).
///
/// The rung methods themselves are `private` on `PlaybackSession` and need a
/// live AVPlayer, so they cannot be invoked from a unit test. What is
/// asserted here is every pure predicate each rung gates on, in the order
/// the player consults them — so a rung that stopped matching its gate
/// fails here first. The chain as written in the product:
///
///   failure -> `retryThroughProxy` (gateway only) -> `retryRange`
///           -> `retryThroughProxy` -> `retryLive` -> `tryNextLine`
///           (PlaybackSession failure handling; `giveUp` then tries
///           `retryLive` before `tryNextLine`)
///   after `retryRange`, an ignored range or refused certificate goes to
///   `PlaybackRescue` (`rescueLink`), once per episode, within a 20s budget.
///
/// No network, no player.
final class RetryLadderTests: XCTestCase {
    private func coreMedia(_ code: Int, description: String? = nil) -> NSError {
        var info: [String: Any] = [:]
        if let description { info[NSLocalizedDescriptionKey] = description }
        return NSError(domain: "CoreMediaErrorDomain", code: code, userInfo: info)
    }

    // MARK: - retryLive gate: LiveReopen.shouldReopen

    func testLiveReopenAfterPlayingAWhile() {
        var reopen = LiveReopen()
        XCTAssertTrue(reopen.shouldReopen(after: nil, playedFor: .seconds(30)))
        XCTAssertTrue(reopen.shouldReopen(after: nil, playedFor: .seconds(20)))
    }

    func testLiveDoesNotReopenWhenItNeverPlayed() {
        var reopen = LiveReopen()
        XCTAssertFalse(reopen.shouldReopen(after: nil, playedFor: nil))
        XCTAssertFalse(reopen.shouldReopen(after: nil, playedFor: .seconds(5)))
    }

    func testLiveReopensOnceOnContradictingPlaylist() {
        var reopen = LiveReopen()
        let contradiction = coreMedia(-12312)
        XCTAssertTrue(reopen.shouldReopen(after: contradiction, playedFor: nil))
        // The same contradiction does not reopen the room a second time.
        XCTAssertFalse(reopen.shouldReopen(after: contradiction, playedFor: nil))
    }

    func testLiveDoesNotReopenOnOtherFailures() {
        var reopen = LiveReopen()
        XCTAssertFalse(reopen.shouldReopen(after: coreMedia(-12939), playedFor: nil))
        XCTAssertFalse(reopen.shouldReopen(after: URLError(.timedOut), playedFor: nil))
    }

    // MARK: - retryRange gate: PlaybackSession.ignoredRange

    func testIgnoredRangeMatchesCoreMedia12939() {
        XCTAssertTrue(PlaybackSession.ignoredRange(coreMedia(-12939)))
        XCTAssertTrue(PlaybackSession.ignoredRange(NSError(domain: NSOSStatusErrorDomain, code: -12939)))
        XCTAssertFalse(PlaybackSession.ignoredRange(coreMedia(-12312)))
        XCTAssertFalse(PlaybackSession.ignoredRange(nil))
    }

    func testIgnoredRangeFollowsUnderlyingError() {
        let wrapped = NSError(domain: "TestDomain", code: 0,
                              userInfo: [NSUnderlyingErrorKey: coreMedia(-12939)])
        XCTAssertTrue(PlaybackSession.ignoredRange(wrapped))
    }

    func testUnsupportedFormatMatchesCoreMediaFmt() {
        XCTAssertTrue(PlaybackSession.unsupportedFormat(coreMedia(1718449215)))
        XCTAssertFalse(PlaybackSession.unsupportedFormat(coreMedia(-12939)))
        XCTAssertFalse(PlaybackSession.unsupportedFormat(nil))
    }

    // MARK: - retryThroughProxy gates: HLSProxy.recovers / gatewayFailure

    func testProxyRecoversSlowOrUnreadablePlaylists() {
        for code in [-12884, -1002, -12642, -12645, -16170, -12646, -15517, -15519, -16839] {
            XCTAssertTrue(HLSProxy.recovers(coreMedia(code)), "code \(code) should recover through the proxy")
        }
        XCTAssertFalse(HLSProxy.recovers(coreMedia(-12939)))
        XCTAssertFalse(HLSProxy.recovers(nil))
    }

    func testProxyRecoversHTTP400FromBadAddressCharacters() {
        let badAddress = coreMedia(-16845, description: "HTTP 400 Bad Request")
        XCTAssertTrue(HLSProxy.recovers(badAddress))
        let other16845 = coreMedia(-16845, description: "HTTP 404 Not Found")
        XCTAssertFalse(HLSProxy.recovers(other16845))
    }

    func testProxyRecoversUnsupportedURL() {
        XCTAssertTrue(HLSProxy.recovers(URLError(.unsupportedURL)))
        XCTAssertFalse(HLSProxy.recovers(URLError(.timedOut)))
    }

    func testGatewayFailureMatches502To504Only() {
        for code in [-16848, -16849, -16850] {
            XCTAssertTrue(HLSProxy.gatewayFailure(coreMedia(code)), "code \(code) should be a gateway failure")
        }
        XCTAssertFalse(HLSProxy.gatewayFailure(coreMedia(-16845)))
        XCTAssertFalse(HLSProxy.gatewayFailure(nil))
    }

    // MARK: - PlaybackRescue: the last rung

    func testRescueBudgetIsTwentySeconds() {
        XCTAssertEqual(PlaybackRescue.budget, .seconds(20))
    }

    func testRescueAttemptStartsUntried() {
        let attempt = PlaybackRescue.Attempt()
        XCTAssertFalse(attempt.tried)
        XCTAssertFalse(attempt.ready)
        XCTAssertNil(attempt.address)
        XCTAssertNil(attempt.trouble)
    }

    func testRescueTroubleFromIgnoredRange() {
        XCTAssertEqual(PlaybackRescue.trouble(coreMedia(-12939)), .ignoredRange)
        XCTAssertEqual(PlaybackRescue.trouble(NSError(domain: NSOSStatusErrorDomain, code: -12939)), .ignoredRange)
    }

    func testRescueTroubleFromRefusedCertificate() {
        for code in [-1200, -1201, -1202, -1203, -1204] {
            XCTAssertEqual(PlaybackRescue.trouble(NSError(domain: NSURLErrorDomain, code: code)), .insecure,
                           "certificate code \(code) should be insecure")
        }
        let proxy495 = coreMedia(-16845, description: "HTTP 495 Certificate refused")
        XCTAssertEqual(PlaybackRescue.trouble(proxy495), .insecure)
    }

    func testRescueTroubleIsNilForOtherFailures() {
        XCTAssertNil(PlaybackRescue.trouble(coreMedia(-12312)))
        XCTAssertNil(PlaybackRescue.trouble(URLError(.timedOut)))
        XCTAssertNil(PlaybackRescue.trouble(nil))
    }

    func testRescueTroubleFollowsUnderlyingError() {
        let wrapped = NSError(domain: "TestDomain", code: 0,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSURLErrorDomain, code: -1202)])
        XCTAssertEqual(PlaybackRescue.trouble(wrapped), .insecure)
    }

    func testRescueSniffClassifiesBodies() {
        XCTAssertEqual(PlaybackRescue.sniff(Data("#EXTM3U\n#EXT-X-VERSION:3\n".utf8)), .playlist)
        XCTAssertEqual(PlaybackRescue.sniff(Data([0x46, 0x4C, 0x56, 0x01, 0x00, 0x00, 0x00])), .flv)
        XCTAssertEqual(PlaybackRescue.sniff(Data("<!doctype html><html>".utf8)), .page)
        XCTAssertEqual(PlaybackRescue.sniff(Data("ID3\u{03}\u{00}".utf8)), .file)
        XCTAssertEqual(PlaybackRescue.sniff(Data("{\"error\":\"gone\"}".utf8)), .page)
    }

    func testRescueSniffFindsTransportStream() {
        var bytes = [UInt8](repeating: 0, count: 600)
        for offset in [0, 188, 376, 564] { bytes[offset] = 0x47 }
        XCTAssertEqual(PlaybackRescue.sniff(Data(bytes)), .transportStream)
        var tooShort = [UInt8](repeating: 0, count: 200)
        tooShort[0] = 0x47; tooShort[188] = 0x47
        XCTAssertNotEqual(PlaybackRescue.sniff(Data(tooShort)), .transportStream)
    }

    func testRescueFileExtensionFromHeadBytes() {
        let mp4Head = Data([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D])
        XCTAssertEqual(PlaybackRescue.fileExtension(mp4Head, original: "bin"), "mp4")
        let movHead = Data([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x71, 0x74, 0x20, 0x20])
        XCTAssertEqual(PlaybackRescue.fileExtension(movHead, original: "bin"), "mov")
        XCTAssertEqual(PlaybackRescue.fileExtension(Data("ID3".utf8), original: "bin"), "mp3")
        XCTAssertEqual(PlaybackRescue.fileExtension(Data([0xFF, 0xF1]), original: "bin"), "aac")
        XCTAssertEqual(PlaybackRescue.fileExtension(Data(), original: "mp3"), "mp3")
        XCTAssertEqual(PlaybackRescue.fileExtension(Data(), original: "xyz"), "mp4")
    }
}
