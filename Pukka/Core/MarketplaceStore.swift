import Foundation
import Observation

// MARK: - MarketplaceStore
//
// In-memory store for shops + listings. Today it loads a hard-coded seed
// dataset (the three real San Diego shops we interviewed). Production-
// path: swap `loadMockData()` with a call against the consignment backend
// and keep everything else identical — views read through `shops` /
// `listings(for:)` / `featuredListings` and don't care where the bytes
// came from.
//
// `@Observable` + `@MainActor` matches the rest of the app's store
// pattern (ScanStore, AuthService, UserSettings). All mutations stay on
// the main actor so SwiftUI re-renders cleanly.

@Observable
@MainActor
final class MarketplaceStore {
    private(set) var shops: [Shop] = []
    private(set) var listings: [Listing] = []

    init() {
        loadMockData()
    }

    // MARK: - Queries

    /// All listings for a specific shop, Pukka-verified pairs surface
    /// first because that's the trust signal buyers care about most.
    func listings(for shop: Shop) -> [Listing] {
        listings
            .filter { $0.shopID == shop.id }
            .sorted { lhs, rhs in
                if lhs.pukkaVerified != rhs.pukkaVerified {
                    return lhs.pukkaVerified
                }
                return lhs.priceCents > rhs.priceCents
            }
    }

    /// Hero listings for the marketplace home — verified pairs across
    /// every shop, sorted by price desc so the headline pieces land at
    /// the top. Cap at 6 so the carousel doesn't sprawl.
    var featuredListings: [Listing] {
        listings
            .filter { $0.pukkaVerified }
            .sorted { $0.priceCents > $1.priceCents }
            .prefix(6)
            .map { $0 }
    }

    func shop(for listing: Listing) -> Shop? {
        shops.first { $0.id == listing.shopID }
    }

    // MARK: - Mock data
    //
    // Three real shops from the 140B research phase. Listings are
    // representative — model/size/condition combos lifted from rough
    // notes during the interviews. When the backend is live, replace
    // this method with the fetch call and the views don't move.

    private func loadMockData() {
        let kobeys = Shop(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            name: "Kobey's Swap Meet",
            neighborhood: "Midway",
            blurb: "Weekend resellers under one big roof",
            about: "A San Diego institution since 1980. Dozens of independent sneaker resellers post up Fridays through Sundays. Pukka-verified vendors are tagged below.",
            address: "3500 Sports Arena Blvd, San Diego, CA 92110",
            phone: "+1 (619) 226-0650",
            website: URL(string: "https://kobeyswap.com"),
            symbolName: "tent.fill",
            accentHex: 0xE89F3C
        )
        let firekicks = Shop(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            name: "FirekicksSD",
            neighborhood: "Chula Vista",
            blurb: "Authenticated resale, curated drops",
            about: "Family-run consignment shop specializing in Jordans and Yeezys. Every pair on the wall has been authenticated in-house — Pukka scans add a second layer of confidence.",
            address: "Otay Ranch Town Center, Chula Vista, CA 91915",
            phone: "+1 (619) 555-0142",
            website: URL(string: "https://firekickssd.com"),
            symbolName: "flame.fill",
            accentHex: 0xE24E4E
        )
        let shoehabit = Shop(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            name: "Shoe Habit",
            neighborhood: "North Park",
            blurb: "Vintage runners + grail finds",
            about: "Small-batch consignment with a focus on vintage runners, dunks, and harder-to-find collabs. Walk-in appraisals on Saturdays.",
            address: "3025 University Ave, San Diego, CA 92104",
            phone: nil,
            website: URL(string: "https://shoehabit.example.com"),
            symbolName: "shoeprints.fill",
            accentHex: 0x7B7AE6
        )
        self.shops = [kobeys, firekicks, shoehabit]

        // Listings — a deliberate mix of verified and unverified so the
        // UI shows both pill states without us having to fake state.

        self.listings = [
            Listing(
                id: UUID(), shopID: kobeys.id,
                brand: "Nike", model: "Air Jordan 1 High OG Chicago",
                size: "10", condition: .vnds, priceCents: 38500,
                colorway: "White / Black / Varsity Red", releaseYear: 2022,
                notes: "Worn twice indoors. OG box, all tags.",
                pukkaVerified: true, symbolName: "shoeprints.fill"
            ),
            Listing(
                id: UUID(), shopID: kobeys.id,
                brand: "Adidas", model: "Yeezy Boost 350 V2 Zebra",
                size: "9.5", condition: .good, priceCents: 22000,
                colorway: "White / Core Black / Red", releaseYear: 2017,
                notes: "Some sole yellowing — priced accordingly.",
                pukkaVerified: false, symbolName: "shoeprints.fill"
            ),
            Listing(
                id: UUID(), shopID: kobeys.id,
                brand: "New Balance", model: "990v3 Made in USA",
                size: "10.5", condition: .excellent, priceCents: 18500,
                colorway: "Grey", releaseYear: 2023,
                notes: nil,
                pukkaVerified: true, symbolName: "shoeprints.fill"
            ),
            Listing(
                id: UUID(), shopID: firekicks.id,
                brand: "Nike", model: "Travis Scott x Air Jordan 1 Low",
                size: "9", condition: .deadstock, priceCents: 165000,
                colorway: "Mocha", releaseYear: 2019,
                notes: "Full set with receipt from FootLocker.",
                pukkaVerified: true, symbolName: "shoeprints.fill"
            ),
            Listing(
                id: UUID(), shopID: firekicks.id,
                brand: "Nike", model: "Dunk Low Panda",
                size: "10", condition: .excellent, priceCents: 14500,
                colorway: "White / Black", releaseYear: 2021,
                notes: "Lightly worn.",
                pukkaVerified: true, symbolName: "shoeprints.fill"
            ),
            Listing(
                id: UUID(), shopID: firekicks.id,
                brand: "Adidas", model: "Yeezy 700 Wave Runner",
                size: "11", condition: .good, priceCents: 32000,
                colorway: "Solid Grey / Chalk White / Core Black",
                releaseYear: 2017,
                notes: nil,
                pukkaVerified: false, symbolName: "shoeprints.fill"
            ),
            Listing(
                id: UUID(), shopID: shoehabit.id,
                brand: "Nike", model: "SB Dunk Low Strangelove",
                size: "9.5", condition: .deadstock, priceCents: 47500,
                colorway: "Pink / White / Black", releaseYear: 2020,
                notes: "Special box. Heart laces still sealed.",
                pukkaVerified: true, symbolName: "shoeprints.fill"
            ),
            Listing(
                id: UUID(), shopID: shoehabit.id,
                brand: "Nike", model: "Air Max 1 Patta Waves Noise Aqua",
                size: "10", condition: .vnds, priceCents: 21000,
                colorway: "Noise Aqua", releaseYear: 2021,
                notes: nil,
                pukkaVerified: false, symbolName: "shoeprints.fill"
            ),
            Listing(
                id: UUID(), shopID: shoehabit.id,
                brand: "ASICS", model: "Gel-Lyte III Kith Marvel",
                size: "10.5", condition: .excellent, priceCents: 18500,
                colorway: "Cap. America", releaseYear: 2017,
                notes: "Includes Kith collab packaging.",
                pukkaVerified: true, symbolName: "shoeprints.fill"
            )
        ]
    }
}
