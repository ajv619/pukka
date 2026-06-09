import Foundation

// MARK: - Verdict

enum Verdict: String, Codable, Sendable {
    case genuine
    case counterfeit
    case inconclusive

    var displayName: String {
        switch self {
        case .genuine: return "Genuine"
        case .counterfeit: return "Counterfeit"
        case .inconclusive: return "Inconclusive"
        }
    }
}

// MARK: - Scan result (from the Pi)

struct ScanResult: Codable, Equatable, Hashable, Sendable {
    let verdict: Verdict
    let confidence: Double        // 0.0 ... 1.0
    let notes: String?            // optional human-readable detail
    let detectedBrand: String?
    let detectedModel: String?
    // Sensor fingerprint, surfaced so a scanned pair can be registered into the
    // catalog with its real metrics prefilled. Optional + decoded with
    // decodeIfPresent so older Pi responses (and stored scans) still decode.
    let weightGrams: Double?
    let spectralBands: [Double]?
    let materialSpectra: [String: [Double]]?

    init(
        verdict: Verdict,
        confidence: Double,
        notes: String? = nil,
        detectedBrand: String? = nil,
        detectedModel: String? = nil,
        weightGrams: Double? = nil,
        spectralBands: [Double]? = nil,
        materialSpectra: [String: [Double]]? = nil
    ) {
        self.verdict = verdict
        self.confidence = confidence
        self.notes = notes
        self.detectedBrand = detectedBrand
        self.detectedModel = detectedModel
        self.weightGrams = weightGrams
        self.spectralBands = spectralBands
        self.materialSpectra = materialSpectra
    }
}

// MARK: - Material scan targets

enum MaterialScanTarget: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case blackLeather = "black_leather"
    case whiteLeather = "white_leather"
    case suede

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blackLeather: return "Black leather"
        case .whiteLeather: return "White leather"
        case .suede: return "Suede"
        }
    }

    var shortName: String {
        switch self {
        case .blackLeather: return "black"
        case .whiteLeather: return "white"
        case .suede: return "suede"
        }
    }

    var prompt: String {
        "Place the spectral sensor on the \(shortName) material area, then tap scan."
    }
}

// MARK: - Persisted scan record (with metadata)

struct ScanRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let result: ScanResult
    let thumbnailData: Data?      // optional, compressed JPEG

    init(id: UUID = UUID(), timestamp: Date = .now, result: ScanResult, thumbnailData: Data? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.result = result
        self.thumbnailData = thumbnailData
    }
}

// MARK: - User (local only for now)

// `displayName`, `avatarData`, and `memberSince` are `var` because the user
// can edit them from ProfileView. The id and email stay `let` — those are
// identity, not preferences.
//
// `avatarData` stores a small (~300x300) JPEG blob. UserDefaults is fine for
// this size; for anything bigger we'd move to the app's Documents directory.
//
// `memberSince` is optional so existing stored users (who signed in before
// this field existed) still decode. AuthService backfills nil values to
// `.now` on first load — see AuthService.init.
struct User: Codable, Equatable, Sendable {
    let id: UUID
    let email: String
    var displayName: String
    var avatarData: Data?
    var memberSince: Date?

    init(
        id: UUID,
        email: String,
        displayName: String,
        avatarData: Data? = nil,
        memberSince: Date? = nil
    ) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.avatarData = avatarData
        self.memberSince = memberSince
    }
}

// MARK: - Scan flow phases

// Every screen in the scan flow maps to one of these cases. Adding a new
// phase (e.g. `calibrating`) means one new case and one new view — nothing
// else in the app needs to know about it.
enum ScanPhase: Equatable {
    case idle
    case connecting
    case capturing(progress: Double)   // 0.0 ... 1.0
    case materialPrompt(MaterialScanTarget)
    case materialScanning(MaterialScanTarget, progress: Double)
    case authenticating(progress: Double)
    case result(ScanResult)
    case failed(PukkaError)
}

// MARK: - Errors

enum PukkaError: LocalizedError, Equatable {
    case deviceUnreachable
    case captureFailed(String)
    case authenticationFailed(String)
    case invalidResponse
    case cancelled
    case catalogUnreachable
    case registrationFailed(String)

    var errorDescription: String? {
        switch self {
        case .deviceUnreachable: return "Can't reach your Pukka scanner. Check it's powered on and on the same Wi-Fi."
        case .captureFailed(let msg): return "Capture failed: \(msg)"
        case .authenticationFailed(let msg): return "Authentication failed: \(msg)"
        case .invalidResponse: return "The scanner returned an unexpected response."
        case .cancelled: return "Scan cancelled."
        case .catalogUnreachable: return "Can't reach the Pukka database. Check the database address in Settings."
        case .registrationFailed(let msg): return "Couldn't register the shoe: \(msg)"
        }
    }
}

// MARK: - Spectral readings

// A scan's spectral fingerprint comes back from the Pi as a flat `[Double]` of
// raw reflectance values (see ScanResult.spectralBands and pi/server/main.py).
// SpectralChannel pairs each raw value with the wavelength it was read at so the
// app can label it ("R · 610nm = 549.10") instead of showing a bare number.
//
// This replaces the demo build's scripted `DemoChannel`: same idea, but the
// values are whatever the live sensor actually measured rather than fixed deck
// numbers, and there's no genuine "reference" column because a live scan only
// produces the measured side.
struct SpectralChannel: Identifiable, Sendable {
    let id = UUID()
    let symbol: String     // "R"
    let label: String      // "610nm"
    let measured: Double

    /// 0...1 height used by the live spectral bars, scaled against the largest
    /// value in the set so the tallest bar fills the frame.
    func fill(max: Double) -> Double { max > 0 ? Swift.min(1, measured / max) : 0 }
}

enum SpectralReadings {
    /// The AS7263 NIR sensor (pi/server/sensors.py → AS726xSpectralReader)
    /// exposes six bands, read in this order. Symbols R…W match the Sprint 3
    /// data tables so a band lines up with the same label everywhere.
    static let as7263: [(symbol: String, label: String)] = [
        ("R", "610nm"), ("S", "680nm"), ("T", "730nm"),
        ("U", "760nm"), ("V", "810nm"), ("W", "860nm"),
    ]

    /// Map raw band values to labeled channels. When the count matches the
    /// AS7263's six bands we use the real wavelength labels; otherwise (e.g. the
    /// 8-band mock sensor) we fall back to generic band indices so any sensor
    /// the Pi reports still renders.
    static func channels(from bands: [Double]) -> [SpectralChannel] {
        if bands.count == as7263.count {
            return zip(as7263, bands).map { meta, value in
                SpectralChannel(symbol: meta.symbol, label: meta.label, measured: value)
            }
        }
        return bands.enumerated().map { index, value in
            SpectralChannel(symbol: "B\(index + 1)", label: "Band \(index + 1)", measured: value)
        }
    }
}
