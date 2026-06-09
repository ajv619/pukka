import Foundation

// MARK: - Shop
//
// A local sneaker consignment shop. Today these are seed records — three
// real San Diego stores we interviewed for the 140B research phase. When
// the marketplace moves to a real backend, this struct stays the same;
// only the fetch path changes.

struct Shop: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let name: String
    let neighborhood: String   // "North Park", "Pacific Beach", etc.
    let blurb: String          // short tagline shown on cards
    let about: String          // longer copy for the detail screen
    let address: String
    let phone: String?
    let website: URL?
    let symbolName: String     // SF Symbol used as the shop's avatar
    let accentHex: UInt32      // per-shop tint so listings feel keyed to the shop
}

// MARK: - Listing
//
// A single pair of sneakers a shop has consigned. Pukka-verified pairs
// surface a checkmark — those are the ones a buyer can be confident in
// because they've been through the scanner. Non-verified listings still
// appear; the buyer just sees a softer "not verified yet" pill.

struct Listing: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let shopID: UUID
    let brand: String
    let model: String
    let size: String           // US sizing — "9.5", "10W", etc.
    let condition: Condition
    let priceCents: Int        // store as int cents to avoid Double rounding
    let colorway: String?
    let releaseYear: Int?
    let notes: String?         // short merchant note ("VNDS, OG box, no tags")
    let pukkaVerified: Bool    // true if the shop has scanned this pair
    let symbolName: String     // SF Symbol for the listing card placeholder

    enum Condition: String, Codable, CaseIterable, Sendable {
        case deadstock          // brand new, never worn
        case vnds               // very near deadstock
        case excellent
        case good
        case worn

        var displayName: String {
            switch self {
            case .deadstock:    return "Deadstock"
            case .vnds:         return "VNDS"
            case .excellent:    return "Excellent"
            case .good:         return "Good"
            case .worn:         return "Worn"
            }
        }
    }

    /// Formatted price string for display. Uses the user's locale so
    /// non-US users get the right currency symbol once we localise.
    var priceText: String {
        let dollars = Double(priceCents) / 100.0
        return dollars.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }
}
