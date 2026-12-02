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

    func testSummarizeClampsPastKnownTotal() {
        // An unknown-total download's received bytes count toward the numerator,
        // so without a clamp this would read past 100%.
        let progress = DownloadQueueProgress.summarize([(received: 5000, expected: nil), (received: 100, expected: 1000)])
        XCTAssertEqual(progress.received, 5100)
        XCTAssertEqual(progress.expected, 1000)
        XCTAssertEqual(progress.fraction, 1, accuracy: 0.001)
        XCTAssertEqual(progress.percentText, "100%")
        // The sizes part is capped at the known total too, not "5.1 KB of 1 KB".
        XCTAssertEqual(progress.text, "100% · \(DownloadFormat.size(1000)) of \(DownloadFormat.size(1000))")
    }
}
