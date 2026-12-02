import Foundation
import XCTest
@testable import HAoMovie

/// Tests for `PlaybackSession.userErrorMessage` (Sources/HAoMovie/App/PlaybackView.swift):
/// the error screen speaks plain words, not error domains and codes. The
/// technical detail stays in Diagnostics; these tests pin the mapping.
final class PlaybackErrorTests: XCTestCase {
    private func urlError(_ code: Int) -> NSError {
        NSError(domain: NSURLErrorDomain, code: code, userInfo: nil)
    }

    func testNetworkFailuresAskToCheckTheConnection() {
        for code in [NSURLErrorNotConnectedToInternet, NSURLErrorTimedOut, NSURLErrorCannotFindHost,
                     NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost] {
            XCTAssertEqual(PlaybackSession.userErrorMessage(urlError(code)),
                           "Check your connection and try again.", "code \(code)")
        }
    }

    func testNetworkFailureBehindAnUnderlyingError() {
        let wrapped = NSError(domain: "CoreMediaErrorDomain", code: -12939,
                              userInfo: [NSUnderlyingErrorKey: urlError(NSURLErrorNotConnectedToInternet)])
        XCTAssertEqual(PlaybackSession.userErrorMessage(wrapped), "Check your connection and try again.")
    }

    func testNetworkFlagWithoutAnError() {
        XCTAssertEqual(PlaybackSession.userErrorMessage(nil, network: true), "Check your connection and try again.")
    }

    func testUnsupportedFormatSuggestsAnotherLine() {
        // CoreMedia 'fmt?' (1718449215): AVPlayer can't decode what the stream carries.
        XCTAssertEqual(PlaybackSession.userErrorMessage(NSError(domain: "CoreMediaErrorDomain", code: 1718449215)),
                       "This file's format can't be played on this device. Try another line.")
        // AVFoundation -11828/-11829: AVPlayer can't read the file at all.
        XCTAssertEqual(PlaybackSession.userErrorMessage(NSError(domain: "AVFoundationErrorDomain", code: -11828)),
                       "This file's format can't be played on this device. Try another line.")
        XCTAssertEqual(PlaybackSession.userErrorMessage(NSError(domain: "AVFoundationErrorDomain", code: -11829)),
                       "This file's format can't be played on this device. Try another line.")
    }

    func testExpiredLinkBeatsNetwork() {
        // A refused link is usually an expired one: that is what the viewer is told, even when the
        // failure underneath also looks like a connection problem.
        XCTAssertEqual(PlaybackSession.userErrorMessage(urlError(NSURLErrorCannotConnectToHost), expired: true),
                       "This episode's link may have expired. Open it again, or try another line.")
    }

    func testNoFailureIsTheGenericMessage() {
        XCTAssertEqual(PlaybackSession.userErrorMessage(nil),
                       "This media cannot be played. Try another channel or source.")
    }

    func testUnmappedFailureKeepsTheSystemText() {
        let failure = NSError(domain: "CoreMediaErrorDomain", code: -12939, userInfo: nil)
        XCTAssertEqual(PlaybackSession.userErrorMessage(failure), failure.localizedDescription)
    }
}
