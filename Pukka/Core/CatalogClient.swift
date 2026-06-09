import Foundation

// CatalogClient is the app's gateway to the shoe database. Same shape as
// PiClient: a protocol with a real LAN implementation, an in-memory mock, and a
// router that picks between them based on whether a catalog address is set in
// Settings — so the app is fully usable with no backend and switches to the
// real Docker service the moment an address is entered.
protocol CatalogClient: AnyObject, Sendable {
    func ping() async -> Bool
    func listShoes() async throws -> [ShoeEntry]
    func addShoe(_ payload: ShoeCreatePayload) async throws -> RegisteredShoe
    func certificate(forShoeID id: String) async throws -> Certificate
    func stats() async throws -> CatalogStats
}

// MARK: - RoutingCatalogClient

final class RoutingCatalogClient: CatalogClient, @unchecked Sendable {
    private let mock: any CatalogClient
    private let lan: LANCatalogClient

    init(mock: any CatalogClient = MockCatalogClient(), lan: LANCatalogClient = LANCatalogClient()) {
        self.mock = mock
        self.lan = lan
    }

    // Per-call routing is fine here (unlike the scan flow, catalog calls are
    // independent one-shots). LAN when an address is configured, else mock.
    private var backend: any CatalogClient {
        LANCatalogClient.configuredHost() != nil ? lan : mock
    }

    func ping() async -> Bool { await backend.ping() }
    func listShoes() async throws -> [ShoeEntry] { try await backend.listShoes() }
    func addShoe(_ payload: ShoeCreatePayload) async throws -> RegisteredShoe { try await backend.addShoe(payload) }
    func certificate(forShoeID id: String) async throws -> Certificate { try await backend.certificate(forShoeID: id) }
    func stats() async throws -> CatalogStats { try await backend.stats() }
}

// MARK: - LANCatalogClient (the real Docker backend over HTTP)

final class LANCatalogClient: CatalogClient, @unchecked Sendable {
    static let hostDefaultsKey = "pukka.settings.catalogHost"
    static let defaultPort = 8000

    /// Configured address, trimmed; nil if blank. Accepts "host" or "host:port".
    static func configuredHost() -> String? {
        let raw = UserDefaults.standard.string(forKey: hostDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw, !raw.isEmpty else { return nil }
        return raw
    }

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    // MARK: Endpoint resolution

    private func endpoint() throws -> (host: String, port: Int) {
        guard let configured = Self.configuredHost() else { throw PukkaError.catalogUnreachable }
        if let colon = configured.lastIndex(of: ":"),
           let port = Int(configured[configured.index(after: colon)...]),
           !configured[..<colon].contains(":") {
            return (String(configured[..<colon]), port)
        }
        return (configured, Self.defaultPort)
    }

    private func url(_ path: String) throws -> URL {
        let (host, port) = try endpoint()
        guard let url = URL(string: "http://\(host):\(port)\(path)") else {
            throw PukkaError.catalogUnreachable
        }
        return url
    }

    // MARK: CatalogClient

    func ping() async -> Bool {
        guard let url = try? url("/health") else { return false }
        do {
            let (_, response) = try await session.data(from: url)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func listShoes() async throws -> [ShoeEntry] {
        let (data, response) = try await session.data(from: try url("/shoes"))
        try ensureSuccess(response)
        return try decode([ShoeEntry].self, from: data)
    }

    func addShoe(_ payload: ShoeCreatePayload) async throws -> RegisteredShoe {
        var request = URLRequest(url: try url("/shoes"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PukkaError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            throw PukkaError.registrationFailed(serverDetail(data) ?? "HTTP \(http.statusCode)")
        }
        return try decode(RegisteredShoe.self, from: data)
    }

    func certificate(forShoeID id: String) async throws -> Certificate {
        let (data, response) = try await session.data(from: try url("/shoes/\(id)/certificate"))
        try ensureSuccess(response)
        return try decode(Certificate.self, from: data)
    }

    func stats() async throws -> CatalogStats {
        let (data, response) = try await session.data(from: try url("/stats"))
        try ensureSuccess(response)
        return try decode(CatalogStats.self, from: data)
    }

    // MARK: Helpers

    private func ensureSuccess(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw PukkaError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw PukkaError.catalogUnreachable }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder.catalog.decode(type, from: data) }
        catch { throw PukkaError.invalidResponse }
    }

    private func serverDetail(_ data: Data) -> String? {
        let json = try? JSONSerialization.jsonObject(with: data)
        return (json as? [String: Any])?["detail"] as? String
    }
}

// MARK: - MockCatalogClient (in-memory; keeps the app usable with no backend)

final class MockCatalogClient: CatalogClient, @unchecked Sendable {
    private let lock = NSLock()
    private var shoes: [ShoeEntry]
    private var certs: [String: Certificate]

    init() {
        let seeds = MockCatalogClient.seedEntries()
        self.shoes = seeds.map(\.shoe)
        self.certs = Dictionary(uniqueKeysWithValues: seeds.map { ($0.shoe.id, $0.certificate) })
    }

    func ping() async -> Bool { true }

    func listShoes() async throws -> [ShoeEntry] {
        lock.lock(); defer { lock.unlock() }
        return shoes
    }

    func addShoe(_ payload: ShoeCreatePayload) async throws -> RegisteredShoe {
        let entry = ShoeEntry(
            id: UUID().uuidString,
            createdAt: .now,
            brand: payload.brand,
            model: payload.model,
            colorway: payload.colorway,
            styleCode: payload.styleCode,
            sizeUS: payload.sizeUS,
            releaseYear: payload.releaseYear,
            condition: payload.condition,
            declaredValueCents: payload.declaredValueCents,
            boxIncluded: payload.boxIncluded,
            accessories: payload.accessories,
            notes: payload.notes,
            weightGrams: payload.weightGrams,
            spectralBands: payload.spectralBands,
            registrantName: payload.registrantName,
            shopName: payload.shopName,
            photoCount: payload.photoCount,
            thumbnailB64: payload.thumbnailB64,
            verified: true
        )
        let cert = MockCatalogClient.makeCertificate(for: entry)
        lock.lock()
        shoes.insert(entry, at: 0)
        certs[entry.id] = cert
        lock.unlock()
        return RegisteredShoe(shoe: entry, certificate: cert)
    }

    func certificate(forShoeID id: String) async throws -> Certificate {
        lock.lock(); defer { lock.unlock() }
        guard let cert = certs[id] else { throw PukkaError.invalidResponse }
        return cert
    }

    func stats() async throws -> CatalogStats {
        lock.lock(); let snapshot = shoes; lock.unlock()
        var byBrand: [String: Int] = [:]
        var byContributor: [String: Int] = [:]
        for s in snapshot {
            byBrand[s.brand, default: 0] += 1
            byContributor[s.registrantName, default: 0] += 1
        }
        let contributors = byContributor
            .sorted { $0.value > $1.value }
            .map { ContributorStat(name: $0.key, count: $0.value, tier: Self.tier(for: $0.value)) }
        return CatalogStats(totalShoes: snapshot.count, byBrand: byBrand, contributors: contributors)
    }

    // MARK: Mock helpers

    static func tier(for count: Int) -> String {
        count >= 10 ? "Gold" : (count >= 5 ? "Silver" : "Bronze")
    }

    static func makeCertificate(for shoe: ShoeEntry) -> Certificate {
        let number = "PUKKA-" + String(shoe.id.replacingOccurrences(of: "-", with: "").prefix(8)).uppercased()
        return Certificate(
            certNumber: number,
            shoeId: shoe.id,
            issuedAt: .now,
            expiresAt: Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now,
            registrant: shoe.registrantName,
            coverageValueCents: shoe.declaredValueCents,
            coverageStatement: "This pair is authenticated and registered with Pukka and covered by the Pukka Authenticity Guarantee up to its declared value of \(shoe.valueText) for one year from issuance.",
            verificationHash: String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()),
            status: "active"
        )
    }

    private static func seedEntries() -> [RegisteredShoe] {
        let samples: [(String, String, String, String, String, Int, Int, String)] = [
            ("Nike", "Air Jordan 1 Retro High OG", "Chicago", "DZ5485-612", "10", 38500, 415, "FirekicksSD"),
            ("Nike", "Dunk Low", "Panda", "DD1391-100", "9.5", 14500, 420, "Shoe Habit"),
            ("New Balance", "990v3 Made in USA", "Grey", "M990GL3", "10.5", 18500, 470, "Kobey's Swap Meet"),
        ]
        return samples.map { brand, model, colorway, sku, size, valueCents, weight, shop in
            let entry = ShoeEntry(
                id: UUID().uuidString, createdAt: .now, brand: brand, model: model,
                colorway: colorway, styleCode: sku, sizeUS: size, releaseYear: 2022,
                condition: "deadstock", declaredValueCents: valueCents, boxIncluded: true,
                accessories: nil, notes: nil, weightGrams: Double(weight),
                spectralBands: [0.31, 0.42, 0.55, 0.61, 0.58, 0.49, 0.37, 0.29],
                registrantName: shop, shopName: shop, photoCount: 3, thumbnailB64: nil, verified: true
            )
            return RegisteredShoe(shoe: entry, certificate: makeCertificate(for: entry))
        }
    }
}
