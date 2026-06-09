import Foundation

// MARK: - Catalog models
//
// These mirror the JSON from the catalog backend (Pukka/backend) exactly —
// camelCase keys, same field names. The catalog is the "database of shoes":
// resellers register authenticated pairs (ShoeEntry), each gets an
// authenticity Certificate (the insurance), and the registry shows everyone's
// contribution stats (the incentive).

// MARK: ShoeEntry (a registered reference pair)

struct ShoeEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let createdAt: Date
    let brand: String
    let model: String
    let colorway: String?
    let styleCode: String?        // SKU
    let sizeUS: String?
    let releaseYear: Int?
    let condition: String
    let declaredValueCents: Int
    let boxIncluded: Bool
    let accessories: String?
    let notes: String?
    let weightGrams: Double?       // sensor fingerprint
    let spectralBands: [Double]?   // sensor fingerprint
    let registrantName: String
    let shopName: String?
    let photoCount: Int
    let thumbnailB64: String?
    let verified: Bool

    /// Human-readable condition, reusing the marketplace condition vocabulary.
    var conditionDisplay: String {
        Listing.Condition(rawValue: condition)?.displayName ?? condition.capitalized
    }

    var valueText: String { CatalogFormat.usd(cents: declaredValueCents) }

    /// "Nike Air Jordan 1 Retro High OG" — brand + model, de-duplicated if the
    /// model already leads with the brand.
    var title: String {
        model.lowercased().hasPrefix(brand.lowercased()) ? model : "\(brand) \(model)"
    }
}

// MARK: Certificate (the insurance record)

struct Certificate: Codable, Equatable, Hashable, Sendable {
    let certNumber: String
    let shoeId: String
    let issuedAt: Date
    let expiresAt: Date
    let registrant: String
    let coverageValueCents: Int
    let coverageStatement: String
    let verificationHash: String
    let status: String

    var coverageText: String { CatalogFormat.usd(cents: coverageValueCents) }
}

/// Response of POST /shoes — the registered pair plus its fresh certificate.
struct RegisteredShoe: Codable, Equatable, Sendable {
    let shoe: ShoeEntry
    let certificate: Certificate
}

// MARK: Stats (the incentive: contribution tiers)

struct ContributorStat: Codable, Identifiable, Equatable, Hashable, Sendable {
    let name: String
    let count: Int
    let tier: String
    var id: String { name }
}

struct CatalogStats: Codable, Equatable, Sendable {
    let totalShoes: Int
    let byBrand: [String: Int]
    let contributors: [ContributorStat]
}

// MARK: - Add-shoe form draft
//
// Mutable working copy the guided Add-Shoe flow binds to. `payload()` turns it
// into the POST /shoes body. Validation helpers gate the "next" buttons.

struct ShoeDraft {
    var brand = ""
    var model = ""
    var colorway = ""
    var styleCode = ""
    var sizeUS = ""
    var releaseYear = ""           // text field; parsed on submit
    var condition: Listing.Condition = .deadstock
    var declaredValueDollars = ""  // text field; parsed on submit
    var boxIncluded = true
    var accessories = ""
    var notes = ""
    var weightGrams = ""           // text field; entered by hand on the identity step
    var spectralBands: [Double]? = nil   // captured live from the scan; not hand-typed
    var registrantName = ""
    var shopName = ""
    var photoCount = 0
    var thumbnailB64: String? = nil

    var isIdentityValid: Bool {
        !brand.trimmed.isEmpty && !model.trimmed.isEmpty
    }

    var declaredValueCents: Int {
        let cleaned = declaredValueDollars.filter { $0.isNumber || $0 == "." }
        return Int((Double(cleaned) ?? 0) * 100)
    }

    func payload() -> ShoeCreatePayload {
        ShoeCreatePayload(
            brand: brand.trimmed,
            model: model.trimmed,
            colorway: colorway.trimmedOrNil,
            styleCode: styleCode.trimmedOrNil,
            sizeUS: sizeUS.trimmedOrNil,
            releaseYear: Int(releaseYear.trimmed),
            condition: condition.rawValue,
            declaredValueCents: declaredValueCents,
            boxIncluded: boxIncluded,
            accessories: accessories.trimmedOrNil,
            notes: notes.trimmedOrNil,
            weightGrams: Double(weightGrams.trimmed),
            spectralBands: spectralBands,
            registrantName: registrantName.trimmedOrNil ?? "Me",
            shopName: shopName.trimmedOrNil,
            photoCount: photoCount,
            thumbnailB64: thumbnailB64
        )
    }
}

/// POST /shoes request body. Matches the backend `ShoeCreate` schema.
struct ShoeCreatePayload: Encodable, Sendable {
    var brand: String
    var model: String
    var colorway: String?
    var styleCode: String?
    var sizeUS: String?
    var releaseYear: Int?
    var condition: String
    var declaredValueCents: Int
    var boxIncluded: Bool
    var accessories: String?
    var notes: String?
    var weightGrams: Double?
    var spectralBands: [Double]?
    var registrantName: String
    var shopName: String?
    var photoCount: Int
    var thumbnailB64: String?
}

// MARK: - Formatting + JSON helpers

enum CatalogFormat {
    static func usd(cents: Int) -> String {
        (Double(cents) / 100).formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedOrNil: String? { trimmed.isEmpty ? nil : trimmed }
}

// The backend serializes datetimes a few ways depending on the DB (Postgres
// returns no timezone offset, e.g. "2026-05-29T23:23:58"). This decoder accepts
// ISO8601 with fractional seconds, with an offset/Z, or a plain offset-less
// timestamp (assumed UTC).
extension JSONDecoder {
    static let catalog: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let raw = try d.singleValueContainer().decode(String.self)
            if let date = CatalogDate.parse(raw) { return date }
            throw DecodingError.dataCorrupted(.init(
                codingPath: d.codingPath,
                debugDescription: "Unrecognized date: \(raw)"
            ))
        }
        return decoder
    }()
}

enum CatalogDate {
    private static let isoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let plain: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    static func parse(_ s: String) -> Date? {
        isoFraction.date(from: s) ?? iso.date(from: s) ?? plain.date(from: s)
    }
}
