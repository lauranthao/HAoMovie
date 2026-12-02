import XCTest
@testable import HAoMovie

/// Phase 4: the Downloads queue header's overall progress. `summarize` takes
/// plain (received, expected) pairs so the math is testable without building
/// `DownloadItem`s.
final class DownloadQueueProgressTests: XCTestCase {

    func testSummarizeEmpty() {
        let progress = DownloadQueueProgress.summarize([])
        XCTAssertEqual(progress.received, 0)
        XCTAssertNil(progress.expected)
        XCTAssertEqual(progress.fraction, 0)
        XCTAssertEqual(progress.percentText, "0%")
    }

    func testSummarizeAddsKnownSizes() {
        let progress = DownloadQueueProgress.summarize([(received: 300, expected: 1000), (received: 100, expected: 1000)])
        XCTAssertEqual(progress.received, 400)
        XCTAssertEqual(progress.expected, 2000)
        XCTAssertEqual(progress.fraction, 0.2, accuracy: 0.001)
        XCTAssertEqual(progress.percentText, "20%")
    }

    func testSummarizeIgnoresUnknownTotals() {
        let progress = DownloadQueueProgress.summarize([(received: 50, expected: nil), (received: 100, expected: 1000)])
        XCTAssertEqual(progress.received, 150)
        XCTAssertEqual(progress.expected, 1000)
        XCTAssertEqual(progress.fraction, 0.15, accuracy: 0.001)
    }

    func testSummarizeNoKnownTotal() {
        let progress = DownloadQueueProgress.summarize([(received: 50, expected: nil)])
        XCTAssertNil(progress.expected)
        XCTAssertEqual(progress.fraction, 0)
        XCTAssertEqual(progress.percentText, "0%")
    }

    func testPercentRoundsDown() {
        let progress = DownloadQueueProgress.summarize([(received: 1, expected: 3)])
        XCTAssertEqual(progress.percentText, "33%")
    }
}
