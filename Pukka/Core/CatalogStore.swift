import Foundation
import Observation

// CatalogStore is the @Observable the Registry UI binds to. It owns the list of
// registered shoes + aggregate stats and talks to the CatalogClient. Same
// store pattern as MarketplaceStore / ScanStore: all state mutated on the main
// actor so SwiftUI re-renders cleanly.
@Observable
@MainActor
final class CatalogStore {
    private(set) var shoes: [ShoeEntry] = []
    private(set) var stats: CatalogStats?
    private(set) var isLoading = false
    private(set) var lastError: String?

    private let client: any CatalogClient

    init(client: any CatalogClient) {
        self.client = client
    }

    /// Pull the current catalog + stats. Safe to call repeatedly (e.g. on tab
    /// appear and after a registration).
    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let shoesResult = client.listShoes()
            async let statsResult = client.stats()
            self.shoes = try await shoesResult
            self.stats = try await statsResult
            self.lastError = nil
        } catch {
            self.lastError = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the shoe database."
        }
    }

    /// Register a pair and refresh. Returns the issued certificate so the
    /// success screen can show it. Throws so the form can surface failures.
    func register(_ payload: ShoeCreatePayload) async throws -> RegisteredShoe {
        let registered = try await client.addShoe(payload)
        await refresh()
        return registered
    }

    func certificate(for shoe: ShoeEntry) async throws -> Certificate {
        try await client.certificate(forShoeID: shoe.id)
    }
}
