import Foundation
import Network

// PiClient is the single protocol every scan flow depends on. Because it's a
// protocol, the whole app runs today against MockPiClient, and when the Pi
// exposes its HTTP endpoints we swap in LANPiClient without touching any
// view code.
protocol PiClient: AnyObject, Sendable {
    /// Check whether the scanner is currently reachable.
    func ping() async -> Bool

    /// Start the capture sequence on the Pi. Stream progress updates (0-1) via the closure.
    /// Returns a capture ID the caller passes to `authenticate`.
    func capture(onProgress: @escaping @Sendable (Double) -> Void) async throws -> String

    /// Ask the Pi to run authentication on the captured frames. Stream progress, return verdict.
    func authenticate(captureID: String, onProgress: @escaping @Sendable (Double) -> Void) async throws -> ScanResult

    /// Capture one material-specific spectral reading for the current scan.
    func captureMaterial(captureID: String, material: MaterialScanTarget, onProgress: @escaping @Sendable (Double) -> Void) async throws

    /// Abort any in-flight operation.
    func cancel() async
}

// MARK: - MockPiClient

// Realistic simulation of the Pi. Uses a seedable random source so demos are
// repeatable if needed, but defaults to true random. Capture takes ~1.5s,
// authentication takes ~2.5s — both chosen to feel responsive but long
// enough for the progress UI to be useful.
final class MockPiClient: PiClient, @unchecked Sendable {

    private var currentTask: Task<Void, Never>?

    func ping() async -> Bool {
        try? await Task.sleep(nanoseconds: 150_000_000)
        return true
    }

    func capture(onProgress: @escaping @Sendable (Double) -> Void) async throws -> String {
        try await simulateProgress(duration: 1.5, onProgress: onProgress)
        return UUID().uuidString
    }

    func captureMaterial(captureID: String, material: MaterialScanTarget, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try await simulateProgress(duration: 0.9, onProgress: onProgress)
    }

    func authenticate(captureID: String, onProgress: @escaping @Sendable (Double) -> Void) async throws -> ScanResult {
        try await simulateProgress(duration: 2.5, onProgress: onProgress)

        // Simulated sensor fingerprint so registering a scanned pair can prefill
        // real-looking metrics even with no hardware attached.
        let weight = (Double.random(in: 280...460) * 10).rounded() / 10
        let spectral = (0..<8).map { _ in (Double.random(in: 0.2...0.9) * 100).rounded() / 100 }
        let materialSpectra = Dictionary(uniqueKeysWithValues: MaterialScanTarget.allCases.map { target in
            (
                target.rawValue,
                (0..<6).map { _ in (Double.random(in: 5...240) * 100).rounded() / 100 }
            )
        })

        // Weight toward genuine for the demo, but include some variety
        let roll = Double.random(in: 0..<1)
        if roll < 0.65 {
            return ScanResult(
                verdict: .genuine,
                confidence: Double.random(in: 0.88...0.99),
                notes: "All features matched the reference library.",
                detectedBrand: "Nike",
                detectedModel: "Air Jordan 1 Retro High",
                weightGrams: weight,
                spectralBands: spectral,
                materialSpectra: materialSpectra
            )
        } else if roll < 0.90 {
            return ScanResult(
                verdict: .counterfeit,
                confidence: Double.random(in: 0.78...0.95),
                notes: "Stitch pattern and toe box profile deviate from reference.",
                detectedBrand: "Nike",
                detectedModel: "Air Jordan 1 Retro High (claimed)",
                weightGrams: weight,
                spectralBands: spectral,
                materialSpectra: materialSpectra
            )
        } else {
            return ScanResult(
                verdict: .inconclusive,
                confidence: Double.random(in: 0.45...0.65),
                notes: "Low-light capture. Try rescanning with better lighting.",
                detectedBrand: nil,
                detectedModel: nil,
                weightGrams: weight,
                spectralBands: spectral,
                materialSpectra: materialSpectra
            )
        }
    }

    func cancel() async {
        currentTask?.cancel()
    }

    // Emit N progress updates spread across `duration` seconds.
    private func simulateProgress(duration: TimeInterval, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        let steps = 30
        let stepNanos = UInt64((duration / Double(steps)) * 1_000_000_000)
        for i in 1...steps {
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: stepNanos)
            let progress = Double(i) / Double(steps)
            onProgress(progress)
        }
    }
}

// MARK: - RoutingPiClient

// The client the app actually injects. It picks a backend based on whether a
// scanner address is configured in Settings:
//   - address set   → LANPiClient (the real Pi over HTTP + WebSocket)
//   - address blank  → MockPiClient (the built-in demo, no hardware needed)
//
// The backend is locked in at ping()/capture() time and reused for the rest of
// that scan, so a host change mid-scan can't split a capture/authenticate pair
// across two backends. This is what gives us "manual host + mock fallback"
// without any relaunch: type an address in Settings and the next scan goes to
// the Pi; clear it and you're back on the demo.
final class RoutingPiClient: PiClient, @unchecked Sendable {
    private let mock: any PiClient
    private let lan: LANPiClient
    private let lock = NSLock()
    private var active: (any PiClient)?

    init(mock: any PiClient = MockPiClient(), lan: LANPiClient = LANPiClient()) {
        self.mock = mock
        self.lan = lan
    }

    private func selectBackend() -> any PiClient {
        let chosen: any PiClient = LANPiClient.configuredHost() != nil ? lan : mock
        lock.lock(); active = chosen; lock.unlock()
        return chosen
    }

    private var current: any PiClient {
        lock.lock(); defer { lock.unlock() }
        return active ?? mock
    }

    func ping() async -> Bool {
        await selectBackend().ping()
    }

    func capture(onProgress: @escaping @Sendable (Double) -> Void) async throws -> String {
        try await selectBackend().capture(onProgress: onProgress)
    }

    func authenticate(captureID: String, onProgress: @escaping @Sendable (Double) -> Void) async throws -> ScanResult {
        try await current.authenticate(captureID: captureID, onProgress: onProgress)
    }

    func captureMaterial(captureID: String, material: MaterialScanTarget, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try await current.captureMaterial(captureID: captureID, material: material, onProgress: onProgress)
    }

    func cancel() async {
        await current.cancel()
    }
}

// MARK: - LANPiClient (real hardware over HTTP + WebSocket)

// Talks to pi/server/main.py. The scan is two phases that mirror the server:
//   capture()      → POST /capture, then stream WS /capture/{id}/progress
//                    until phase == "captured", pushing progress to the bar.
//   authenticate() → POST /capture/{id}/authenticate, stream the same WS until
//                    phase == "done", then GET /capture/{id}/result.
// The host is read fresh from UserDefaults on every call (see configuredHost),
// so editing the address in Settings takes effect immediately.
final class LANPiClient: PiClient, @unchecked Sendable {

    /// UserDefaults key for the scanner address. UserSettings reads/writes the
    /// same key, so the Settings text field and this client never diverge.
    static let hostDefaultsKey = "pukka.settings.scannerHost"
    static let defaultPort = 8080

    /// Seconds of WebSocket silence before a scan is treated as stalled. Normal
    /// progress snapshots arrive every couple of seconds, so this only trips on a
    /// real stall — socket still open, server stopped sending — and fails fast
    /// into FailureView (one tap to retry or drop to Tier B) instead of leaving
    /// the progress bar frozen until someone notices and cancels by hand. Raise
    /// it if a venue's network makes legitimate scans this slow.
    static let messageIdleTimeout: TimeInterval = 20

    /// The configured address, trimmed; nil if blank (→ caller falls back to mock).
    /// Accepts "pukka-pi.local", "192.168.1.50", or "host:port".
    static func configuredHost() -> String? {
        let raw = UserDefaults.standard.string(forKey: hostDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw, !raw.isEmpty else { return nil }
        return raw
    }

    private let session: URLSession
    private let lock = NSLock()
    private weak var liveSocket: URLSessionWebSocketTask?
    private var lastCaptureID: String?
    private var stalledOut = false   // set by the idle watchdog; guarded by `lock`

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 120   // a capture+auth pass can be slow on real hardware
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    // MARK: Endpoint resolution

    private func endpoint() throws -> (host: String, port: Int) {
        guard let configured = Self.configuredHost() else { throw PukkaError.deviceUnreachable }
        // Split an optional ":port" suffix. Guard against IPv6 (multiple colons)
        // by only treating the last segment as a port when it's purely numeric.
        if let colon = configured.lastIndex(of: ":"),
           let port = Int(configured[configured.index(after: colon)...]),
           !configured[..<colon].contains(":") {
            return (String(configured[..<colon]), port)
        }
        return (configured, Self.defaultPort)
    }

    private func url(scheme: String, path: String) throws -> URL {
        let (host, port) = try endpoint()
        guard let url = URL(string: "\(scheme)://\(host):\(port)\(path)") else {
            throw PukkaError.deviceUnreachable
        }
        return url
    }

    // MARK: PiClient

    func ping() async -> Bool {
        guard let url = try? url(scheme: "http", path: "/ping") else { return false }
        do {
            let (_, response) = try await session.data(from: url)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func capture(onProgress: @escaping @Sendable (Double) -> Void) async throws -> String {
        let (data, response) = try await session.data(for: post(path: "/capture"))
        try ensureSuccess(response, fallback: .deviceUnreachable)
        let captureID = try decode(CaptureStarted.self, from: data).captureID

        lock.lock(); lastCaptureID = captureID; lock.unlock()

        try await streamProgress(
            captureID: captureID,
            completionPhase: "captured",
            onProgress: onProgress
        ) { PukkaError.captureFailed($0) }

        return captureID
    }

    func authenticate(captureID: String, onProgress: @escaping @Sendable (Double) -> Void) async throws -> ScanResult {
        let (_, response) = try await session.data(
            for: post(path: "/capture/\(captureID)/authenticate")
        )
        try ensureSuccess(response, fallback: .authenticationFailed("scanner rejected the request"))

        try await streamProgress(
            captureID: captureID,
            completionPhase: "done",
            onProgress: onProgress
        ) { PukkaError.authenticationFailed($0) }

        let (data, resultResponse) = try await session.data(
            from: try url(scheme: "http", path: "/capture/\(captureID)/result")
        )
        try ensureSuccess(resultResponse, fallback: .invalidResponse)
        return try decode(ScanResult.self, from: data)
    }

    func captureMaterial(captureID: String, material: MaterialScanTarget, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        onProgress(0.05)
        let (_, response) = try await session.data(
            for: post(path: "/capture/\(captureID)/material/\(material.rawValue)")
        )
        try ensureSuccess(response, fallback: .captureFailed("scanner rejected the \(material.displayName) material scan"))
        onProgress(1.0)
    }

    func cancel() async {
        lock.lock()
        let socket = liveSocket
        let captureID = lastCaptureID
        lock.unlock()

        socket?.cancel(with: .goingAway, reason: nil)
        // Best-effort: tell the Pi to stop so it isn't left mid-capture.
        if let captureID, let request = try? post(path: "/capture/\(captureID)/cancel") {
            _ = try? await session.data(for: request)
        }
        // Note: we deliberately don't invalidate `session` — it's reused for
        // the next scan. Invalidating would permanently kill the client.
    }

    // MARK: WebSocket progress stream

    // Connects to /capture/{id}/progress and reads snapshots until the phase
    // reaches `completionPhase`. Pushes progress for the in-flight phase, maps
    // "failed" to `makeError(serverMessage)`, and "cancelled" to a real
    // CancellationError so ScanCoordinator shows the right thing.
    private func streamProgress(
        captureID: String,
        completionPhase: String,
        onProgress: @escaping @Sendable (Double) -> Void,
        makeError: @escaping (String) -> PukkaError
    ) async throws {
        let socket = session.webSocketTask(with: try url(scheme: "ws", path: "/capture/\(captureID)/progress"))
        lock.lock(); liveSocket = socket; lock.unlock()
        socket.resume()
        defer {
            socket.cancel(with: .goingAway, reason: nil)
            lock.lock(); if liveSocket === socket { liveSocket = nil }; lock.unlock()
        }

        while true {
            try Task.checkCancellation()

            // Idle watchdog: if no snapshot arrives within messageIdleTimeout,
            // close the socket and flag the stall, so a frozen progress bar
            // fails fast into FailureView instead of hanging until someone
            // notices and cancels by hand. Re-armed every loop, so it measures
            // the gap between snapshots, not total scan time.
            lock.lock(); stalledOut = false; lock.unlock()
            let watchdog = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.messageIdleTimeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.stallLiveSocket()
            }

            let message: URLSessionWebSocketTask.Message
            do {
                message = try await socket.receive()
                watchdog.cancel()
            } catch {
                watchdog.cancel()
                lock.lock(); let stalled = stalledOut; lock.unlock()
                if stalled { throw makeError("the scanner stopped responding") }
                throw error
            }

            let text: String
            switch message {
            case .string(let s): text = s
            case .data(let d): text = String(decoding: d, as: UTF8.self)
            @unknown default: continue
            }

            guard let snap = try? decode(ProgressSnapshot.self, from: Data(text.utf8)) else {
                continue   // ignore anything that isn't a snapshot
            }

            // Order matters: terminal states first, then completion, then progress.
            if snap.phase == "failed" {
                throw makeError(snap.error ?? "the scanner reported a failure")
            } else if snap.phase == "cancelled" {
                throw CancellationError()
            } else if snap.phase == completionPhase {
                onProgress(1.0)
                return
            } else {
                // In-flight phase (capturing / authenticating) or an earlier
                // phase like "queued" — drive the bar, no harm if it's 0.
                onProgress(snap.progress)
            }
        }
    }

    // Called by the idle watchdog when the scanner has gone quiet: flag the
    // stall and close the live socket so the blocked receive() returns and the
    // loop can surface a "scanner stopped responding" failure.
    private func stallLiveSocket() {
        lock.lock()
        stalledOut = true
        let socket = liveSocket
        lock.unlock()
        socket?.cancel(with: .goingAway, reason: nil)
    }

    // MARK: Helpers

    private func post(path: String) throws -> URLRequest {
        var request = URLRequest(url: try url(scheme: "http", path: path))
        request.httpMethod = "POST"
        return request
    }

    private func ensureSuccess(_ response: URLResponse, fallback: PukkaError) throws {
        guard let http = response as? HTTPURLResponse else { throw PukkaError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw fallback }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw PukkaError.invalidResponse
        }
    }

    // Wire types — these match the JSON in pi/server/main.py.
    private struct CaptureStarted: Decodable { let captureID: String }
    private struct ProgressSnapshot: Decodable {
        let phase: String
        let progress: Double
        let error: String?
    }
}

// MARK: - Bonjour browser

// Discovers `_pukka._tcp` services on the LAN. The Pi runs avahi with a
// service file pointing at its HTTP port; this class resolves the first
// advertisement it sees and hands the hostname/port back.
//
// Usage later:
//   let browser = PiBrowser()
//   browser.start { endpoint in client.host = endpoint.host }
final class PiBrowser: Sendable {
    func start(onFound: @escaping @Sendable (_ host: String, _ port: Int) -> Void) {
        let browser = NWBrowser(
            for: .bonjour(type: "_pukka._tcp", domain: nil),
            using: .init()
        )
        browser.browseResultsChangedHandler = { results, _ in
            for result in results {
                if case .service(let name, _, _, _) = result.endpoint {
                    // A full implementation would resolve the NWEndpoint to a
                    // hostname via NWConnection — omitted here for brevity.
                    // The pattern is:
                    //   let conn = NWConnection(to: result.endpoint, using: .tcp)
                    //   conn.stateUpdateHandler = { state in ... read .ready path }
                    onFound(name + ".local", 8080)
                }
            }
        }
        browser.start(queue: .main)
    }
}
