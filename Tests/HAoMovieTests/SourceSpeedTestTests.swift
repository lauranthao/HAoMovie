import Foundation
import XCTest
@testable import HAoMovie

/// Tests for `SourceSpeedTest` / `SpeedTestStore` (Sources/HAoMovie/TVCore/SourceSpeedTest.swift):
/// the probe against a stubbed `URLProtocol` (same pattern as `TMDBClientTests`), the
/// `SourceHealth` recording rules (success feeds the EMA, timeout records nothing, an HTTP
/// status records exactly one failure), cancellation, and the store's test / test-all / cancel.
@MainActor
final class SourceSpeedTestTests: XCTestCase {

    // MARK: - Stub transport

    private final class StubURLProtocol: URLProtocol {
        nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
        nonisolated(unsafe) static var requests: [URLRequest] = []

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let handler = Self.handler else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            do {
                Self.requests.append(request)
                let (response, data) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private var health: SourceHealth!
    private var origin: URL { URL(string: "https://example.invalid/sub.json")! }
    private var entry: SubscriptionEntry { SubscriptionEntry(address: origin.absoluteString, name: "Smoke", enabled: true) }
    private var site: Site {
        Site(key: "smoke-source", name: "Smoke Source", type: 1,
             api: "https://example.invalid/api.php/provide/vod/", raw: [:])
    }
    private var key: String { SourceHealth.key(origin: origin, sourceKey: site.sourceKey) }

    override func setUp() {
        super.setUp()
        health = SourceHealth(file: nil)
        StubURLProtocol.handler = nil
        StubURLProtocol.requests = []
    }

    override func tearDown() {
        StubURLProtocol.handler = nil
        StubURLProtocol.requests = []
        health = nil
        super.tearDown()
    }

    private func makeProbe() -> SourceSpeedTest {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return SourceSpeedTest(session: URLSession(configuration: config), health: health)
    }

    /// The document request gets the document; the Range request gets a 206 with 256 KB.
    private func successHandler() -> ((URLRequest) throws -> (HTTPURLResponse, Data)) {
        { request in
            if request.value(forHTTPHeaderField: "Range") != nil {
                return (HTTPURLResponse(url: request.url!, statusCode: 206, httpVersion: nil, headerFields: nil)!,
                        Data(count: SourceSpeedTest.rangeBytes))
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(count: 100_000))
        }
    }

    // MARK: - Probe outcomes

    func testSuccessMeasuresLatencyAndThroughputAndFeedsHealth() async throws {
        StubURLProtocol.handler = successHandler()
        let probe = makeProbe()
        let outcome = try await probe.probe(entry, sites: [site])
        guard case .measured(let result) = outcome else {
            XCTFail("expected a measured result, got \(outcome)")
            return
        }
        XCTAssertGreaterThanOrEqual(result.latency, 0)
        XCTAssertLessThan(result.latency, 10)
        let throughput = try XCTUnwrap(result.throughputKBps)
        XCTAssertGreaterThan(throughput, 0)
        // The document request carries the subscription user agent and no Range; the second
        // request carries the Range header.
        XCTAssertEqual(StubURLProtocol.requests.count, 2)
        XCTAssertEqual(StubURLProtocol.requests[0].value(forHTTPHeaderField: "User-Agent"),
                       HTTPClient.subscriptionUserAgent)
        XCTAssertNil(StubURLProtocol.requests[0].value(forHTTPHeaderField: "Range"))
        XCTAssertEqual(StubURLProtocol.requests[1].value(forHTTPHeaderField: "Range"),
                       "bytes=0-\(SourceSpeedTest.rangeBytes - 1)")
        // Success feeds the EMA: the site is healthy and has a latency.
        XCTAssertEqual(health.status(site, origin: origin), .healthy)
        let latency = try XCTUnwrap(health.records[key]?.latency)
        XCTAssertGreaterThanOrEqual(latency, 0)
    }

    func testTimeoutRecordsNothing() async throws {
        StubURLProtocol.handler = { _ in throw URLError(.timedOut) }
        let probe = makeProbe()
        let outcome = try await probe.probe(entry, sites: [site])
        XCTAssertEqual(outcome, .timedOut)
        XCTAssertTrue(health.records.isEmpty)
        XCTAssertEqual(health.status(site, origin: origin), .unknown)
    }

    func testHTTPErrorRecordsExactlyOneFailure() async throws {
        StubURLProtocol.handler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }
        let probe = makeProbe()
        let outcome = try await probe.probe(entry, sites: [site])
        XCTAssertEqual(outcome, .http(404))
        XCTAssertEqual(health.records[key]?.failures, 1)
        XCTAssertEqual(health.status(site, origin: origin), .unstable)
        XCTAssertFalse(health.paused(site, origin: origin))
        // A second HTTP failure reaches two in a row, so the cooldown starts.
        let second = try await probe.probe(entry, sites: [site])
        XCTAssertEqual(second, .http(404))
        XCTAssertEqual(health.records[key]?.failures, 2)
        XCTAssertTrue(health.paused(site, origin: origin))
    }

    func testRangeFailureKeepsLatency() async throws {
        StubURLProtocol.handler = { request in
            if request.value(forHTTPHeaderField: "Range") != nil { throw URLError(.cannotConnectToHost) }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(count: 100_000))
        }
        let probe = makeProbe()
        let outcome = try await probe.probe(entry, sites: [site])
        guard case .measured(let result) = outcome else {
            XCTFail("expected a measured result, got \(outcome)")
            return
        }
        XCTAssertNil(result.throughputKBps)
        XCTAssertNotNil(health.records[key]?.latency)
    }

    func testUnreachableRecordsNothing() async throws {
        StubURLProtocol.handler = { _ in throw URLError(.cannotFindHost) }
        let probe = makeProbe()
        let outcome = try await probe.probe(entry, sites: [site])
        XCTAssertEqual(outcome, .unavailable)
        XCTAssertTrue(health.records.isEmpty)
    }

    func testCancellationRecordsNothing() async throws {
        StubURLProtocol.handler = { request in
            Thread.sleep(forTimeInterval: 2)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(count: 1000))
        }
        let probe = makeProbe()
        let task = Task { try await probe.probe(entry, sites: [site]) }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        do {
            let outcome = try await task.value
            XCTFail("expected cancellation, got \(outcome)")
        } catch is CancellationError {
            // Expected: a cancelled probe throws and records nothing.
        }
        XCTAssertTrue(health.records.isEmpty)
    }

    // MARK: - Formatting

    func testFormatLatencyAndThroughput() {
        XCTAssertEqual(SourceSpeedTest.formatLatency(0.32), "320 ms")
        XCTAssertEqual(SourceSpeedTest.formatLatency(0.0004), "0 ms")
        XCTAssertEqual(SourceSpeedTest.formatThroughput(845), "845 KB/s")
        XCTAssertEqual(SourceSpeedTest.formatThroughput(2048), "2.0 MB/s")
    }

    // MARK: - Store

    func testStoreKeepsLastResult() async throws {
        StubURLProtocol.handler = successHandler()
        let store = SpeedTestStore(file: nil)
        let probe = makeProbe()
        store.test(entry, sites: [site], probe: probe)
        await store.finished()
        let record = try XCTUnwrap(store.record(for: entry.address))
        XCTAssertNotNil(record.latency)
        XCTAssertNotNil(record.throughputKBps)
        XCTAssertNil(record.failure)
        XCTAssertFalse(store.isRunning)
    }

    func testStoreKeepsFailureText() async throws {
        StubURLProtocol.handler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }
        let store = SpeedTestStore(file: nil)
        let probe = makeProbe()
        store.test(entry, sites: [site], probe: probe)
        await store.finished()
        let record = try XCTUnwrap(store.record(for: entry.address))
        XCTAssertEqual(record.failure, "HTTP 404")
        XCTAssertNil(record.latency)
    }

    func testStoreTestAllRunsInOrderAndCancelStops() async {
        let slow = SubscriptionEntry(address: "https://example.invalid/slow.json", name: "Slow", enabled: true)
        StubURLProtocol.handler = { request in
            if request.url?.absoluteString.contains("slow.json") == true {
                Thread.sleep(forTimeInterval: 2)
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(count: 1000))
        }
        let store = SpeedTestStore(file: nil)
        let probe = makeProbe()
        store.testAll([(entry, [site]), (slow, [site])], probe: probe)
        // The fast entry finishes; the slow one is still probing.
        try? await Task.sleep(for: .milliseconds(500))
        store.cancel()
        await store.finished()
        XCTAssertNotNil(store.record(for: entry.address)?.latency)
        XCTAssertNil(store.record(for: slow.address))
        XCTAssertFalse(store.isRunning)
        XCTAssertFalse(store.runningAll)
    }

    func testStoreTestCancelsInFlightProbe() async {
        StubURLProtocol.handler = { request in
            Thread.sleep(forTimeInterval: 2)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(count: 1000))
        }
        let store = SpeedTestStore(file: nil)
        let probe = makeProbe()
        store.test(entry, sites: [site], probe: probe)
        store.cancel()
        await store.finished()
        XCTAssertNil(store.record(for: entry.address))
        XCTAssertFalse(store.isRunning)
    }

    // MARK: - Display order

    func testDisplayOrderFastestFirstUntestedLast() {
        let a = SubscriptionEntry(address: "https://example.invalid/a.json")
        let b = SubscriptionEntry(address: "https://example.invalid/b.json")
        let c = SubscriptionEntry(address: "https://example.invalid/c.json")
        let latency: [String: TimeInterval] = [a.address: 0.9, b.address: 0.2]
        // Fastest tested first; the untested one stays last.
        XCTAssertEqual(SpeedTestStore.displayOrder([a, b, c]) { latency[$0.address] }.map(\.address),
                       [b.address, a.address, c.address])
        // Nothing tested: the stored order is untouched.
        XCTAssertEqual(SpeedTestStore.displayOrder([c, a]) { _ in nil }.map(\.address),
                       [c.address, a.address])
    }

    func testFlushWritesWithoutWaitingForDebounce() async throws {
        StubURLProtocol.handler = successHandler()
        let file = FileManager.default.temporaryDirectory
            .appending(path: "speed-test-flush-\(UUID().uuidString).json")
        let store = SpeedTestStore(file: file)
        store.test(entry, sites: [site], probe: makeProbe())
        await store.finished()
        XCTAssertNotNil(store.record(for: entry.address)?.latency)
        // Without flush the file is not there yet (2 s debounce); after flush it is.
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        store.flush()
        let data = try Data(contentsOf: file)
        let saved = try JSONDecoder().decode([String: SpeedTestStore.Record].self, from: data)
        let record = try XCTUnwrap(saved[entry.address])
        XCTAssertNotNil(record.latency)
        try? FileManager.default.removeItem(at: file)
    }
}
