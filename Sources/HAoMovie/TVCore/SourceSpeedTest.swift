import Foundation

/// A small probe of one subscription's host: fetch its document for latency, then take up to
/// 256 KB with a Range request for throughput. One probe at a time, cancellable, 10 seconds per
/// request. A probe never invents numbers: a timeout or any other non-HTTP failure records
/// nothing in `SourceHealth`, and only an HTTP status counts as one failure there.
public struct SourceSpeedTest: Sendable {
    /// Seconds a probe waits for each request.
    public static let timeout: TimeInterval = 10
    /// The most bytes the throughput probe takes, via a Range request.
    public static let rangeBytes = 256 * 1024
    /// The most bytes the latency probe reads: a subscription document is small, and a probe
    /// must not download a multi-megabyte file just to time it.
    public static let documentBytes = 1 * 1024 * 1024

    public struct Result: Codable, Equatable, Sendable {
        /// Seconds until the document's first megabyte arrived (or the whole document, when smaller).
        public var latency: TimeInterval
        /// Kilobytes per second from the Range probe, nil when it produced no usable sample.
        public var throughputKBps: Double?
        public var measuredAt: Date
    }

    public enum Outcome: Sendable, Equatable {
        case measured(Result)
        /// The host did not answer in time: recorded nowhere, no cooldown.
        case timedOut
        /// An HTTP status: one failure in `SourceHealth`, nothing else.
        case http(Int)
        /// Anything else (DNS, refused connection, invalid address): recorded nowhere.
        case unavailable
    }

    private let session: URLSession
    private let health: SourceHealth

    /// `health` has no default: `SourceHealth.shared` is MainActor-isolated and
    /// cannot be a default value of this nonisolated init (two failed attempts
    /// proved `nonisolated` on `shared` / on `SourceHealth.init` do not work
    /// either). Callers on the main actor pass `.shared` explicitly.
    public init(session: URLSession = .shared, health: SourceHealth) {
        self.session = session
        self.health = health
    }

    /// Probes `entry` and records the outcome in `SourceHealth` for its sites. Throws only
    /// `CancellationError`: a cancelled probe records nothing.
    public func probe(_ entry: SubscriptionEntry, sites: [Site]) async throws -> Outcome {
        guard let address = URL(string: entry.address) else { return .unavailable }
        // The address may carry TVBox headers after a `|`; the probe sends them, as a refresh does.
        let (url, headers) = Subscription.headerSuffix(address)
        let outcome: Outcome
        do {
            let request = self.request(url: url, headers: headers, range: nil)
            let fetched = try await fetch(request, limit: Self.documentBytes)
            if let status = fetched.status, !(200..<300).contains(status) {
                outcome = .http(status)
            } else {
                // The document answered: latency is real, so it feeds the EMA of this
                // subscription's sites; the Range probe then samples throughput.
                let latency = fetched.seconds
                let throughput = try await rangeThroughput(url: url, headers: headers)
                let result = Result(latency: latency, throughputKBps: throughput, measuredAt: Date())
                await recordSuccess(result, sites: sites, origin: url)
                return .measured(result)
            }
        } catch let error as URLError where error.code == .timedOut {
            return .timedOut
        } catch let error as URLError where error.code == .cancelled {
            // A cancelled `URLSession.bytes` throws `URLError(.cancelled)`, not
            // `CancellationError`: normalize it, or a user hitting Cancel would
            // record the subscription as unreachable.
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .unavailable
        }
        if case .http(let code) = outcome {
            await recordFailure(code, sites: sites, origin: url)
        }
        return outcome
    }

    /// The Range probe: a second request, only after the document answered. Any failure here
    /// loses only the throughput sample — the source already proved it answers.
    /// Cancellation still throws: swallowing it here would let the probe report
    /// success (and the test-all loop move on) after the user hit Cancel.
    private func rangeThroughput(url: URL, headers: [String: String]) async throws -> Double? {
        do {
            let request = self.request(url: url, headers: headers, range: Self.rangeBytes)
            let fetched = try await fetch(request, limit: Self.rangeBytes)
            guard (fetched.status == nil || (200..<300).contains(fetched.status!)),
                  fetched.bytes > 0, fetched.seconds > 0
            else { return nil }
            return Double(fetched.bytes) / fetched.seconds / 1024
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return nil
        }
    }

    private func request(url: URL, headers: [String: String], range: Int?) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: Self.timeout)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(HTTPClient.subscriptionUserAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        if let range { request.setValue("bytes=0-\(range - 1)", forHTTPHeaderField: "Range") }
        return request
    }

    /// Reads up to `limit` bytes and reports how long that took. Stopping at the limit cancels
    /// the transfer (the `BoundedHTTPData` idiom), so a host that ignores Range does not make
    /// the probe download the whole file.
    private func fetch(_ request: URLRequest, limit: Int) async throws -> (status: Int?, bytes: Int, seconds: Double) {
        let start = ContinuousClock.now
        let (stream, response) = try await session.bytes(for: request)
        defer { stream.task.cancel() }
        let status = (response as? HTTPURLResponse)?.statusCode
        var received = 0
        for try await _ in stream {
            received += 1
            if received >= limit { break }
        }
        try Task.checkCancellation()
        return (status, received, start.duration(to: .now).seconds)
    }

    private func recordSuccess(_ result: Result, sites: [Site], origin: URL) async {
        for site in sites {
            await health.record(site, origin: origin, seconds: result.latency, error: nil)
        }
    }

    private func recordFailure(_ code: Int, sites: [Site], origin: URL) async {
        for site in sites {
            await health.record(site, origin: origin, seconds: 0, error: TVError.http(code))
        }
    }

    /// Whole milliseconds, no decimals: a probe result is a rough guide, not a benchmark.
    public static func formatLatency(_ seconds: TimeInterval) -> String {
        L10n.text("%lld ms", Int((seconds * 1000).rounded()))
    }

    public static func formatThroughput(_ kbps: Double) -> String {
        if kbps >= 1024 { return L10n.text("%.1f MB/s", kbps / 1024) }
        return L10n.text("%lld KB/s", Int(kbps.rounded()))
    }
}

/// One subscription's last speed-test result, kept for the row that shows it. A failed probe
/// keeps the previous numbers (when any) and notes the failure, so a bad day does not blank
/// the last good measurement.
@MainActor @Observable public final class SpeedTestStore {
    public struct Record: Codable, Equatable, Sendable {
        public var latency: TimeInterval?
        public var throughputKBps: Double?
        public var measuredAt: Date
        /// Short failure text from the last probe, nil when it succeeded.
        public var failure: String?
    }

    public private(set) var records: [String: Record] = [:]
    /// The subscription a probe is running on now, nil when idle.
    public private(set) var runningAddress: String?
    /// Whether a test-all run is in progress.
    public private(set) var runningAll = false
    public var isRunning: Bool { runningAddress != nil }

    private let file: URL?
    private var current: Task<Void, Never>?
    private var runID = 0
    private var saveTask: Task<Void, Never>?

    public init(file: URL? = URL.cachesDirectory.appending(path: "speed-test-results.json")) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([String: Record].self, from: data) { records = saved }
    }

    public func record(for address: String) -> Record? { records[address] }

    /// Display order for the subscription list: fastest tested first (lowest
    /// latency), untested last in their own order. The stored order is never
    /// touched — it is the search order ("排列订阅" owns it) — so this sort is
    /// display-only, exactly as the plan requires. Pure: no state is read.
    nonisolated static func displayOrder(_ entries: [SubscriptionEntry], latency: (SubscriptionEntry) -> TimeInterval?) -> [SubscriptionEntry] {
        entries.sorted { a, b in
            switch (latency(a), latency(b)) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return false
            }
        }
    }

    /// Starts a probe of one subscription, cancelling any probe in flight: only one runs.
    public func test(_ entry: SubscriptionEntry, sites: [Site], probe: SourceSpeedTest = SourceSpeedTest(health: .shared)) {
        cancel()
        runID += 1
        let id = runID
        runningAddress = entry.address
        runningAll = false
        current = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.runID == id { self.runningAddress = nil; self.current = nil } }
            do {
                let outcome = try await probe.probe(entry, sites: sites)
                if self.runID == id { self.apply(outcome, to: entry.address) }
            } catch is CancellationError {
                // A cancelled probe records nothing.
            } catch {
                if self.runID == id { self.apply(.unavailable, to: entry.address) }
            }
        }
    }

    /// Probes each subscription in order, one at a time; cancelling stops after the current one.
    public func testAll(_ entries: [(entry: SubscriptionEntry, sites: [Site])], probe: SourceSpeedTest = SourceSpeedTest(health: .shared)) {
        cancel()
        guard !entries.isEmpty else { return }
        runID += 1
        let id = runID
        runningAll = true
        current = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.runID == id { self.runningAll = false; self.runningAddress = nil; self.current = nil } }
            for (entry, sites) in entries {
                if Task.isCancelled { break }
                self.runningAddress = entry.address
                do {
                    let outcome = try await probe.probe(entry, sites: sites)
                    if self.runID == id { self.apply(outcome, to: entry.address) }
                } catch is CancellationError {
                    break
                } catch {
                    if self.runID == id { self.apply(.unavailable, to: entry.address) }
                }
            }
        }
    }

    public func cancel() {
        current?.cancel()
        current = nil
        runningAddress = nil
        runningAll = false
    }

    /// Waits for a probe started by `test` / `testAll` to finish (or be cancelled).
    public func finished() async {
        await current?.value
    }

    private func apply(_ outcome: SourceSpeedTest.Outcome, to address: String) {
        let now = Date()
        var record = records[address] ?? Record(latency: nil, throughputKBps: nil, measuredAt: now, failure: nil)
        switch outcome {
        case .measured(let result):
            record.latency = result.latency
            record.throughputKBps = result.throughputKBps
            record.measuredAt = result.measuredAt
            record.failure = nil
        case .timedOut:
            record.measuredAt = now
            record.failure = L10n.text("Timed out")
        case .http(let code):
            record.measuredAt = now
            record.failure = L10n.text("HTTP %lld", code)
        case .unavailable:
            record.measuredAt = now
            record.failure = L10n.text("Unreachable")
        }
        records[address] = record
        scheduleSave()
    }

    /// Writes pending results now instead of waiting for the debounce — e.g.
    /// when leaving Settings within 2 s of a test, so the result is not lost.
    public func flush() {
        saveTask?.cancel()
        saveTask = nil
        save()
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(records) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Writes after a short pause, so a test-all run saves once.
    private func scheduleSave() {
        guard let file, saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            self.saveTask = nil
            self.save()
        }
    }
}
