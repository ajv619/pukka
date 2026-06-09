import SwiftUI
import UIKit

// MARK: - ShopDetailView
//
// Drilled into from a ShopRow on the Shop tab. Shows the shop's identity
// hero (name, neighborhood, blurb), the about copy in Times New Roman,
// contact actions (call, website, map), and its full inventory below.
//
// The hero is tinted with the shop's per-shop accent so each detail
// screen has its own visual identity while staying within the Pukka
// design language. Brand green still shows up — verified pills, price
// labels, the system tint — so the tab still reads as Pukka's, not a
// generic marketplace.

struct ShopDetailView: View {
    let shop: Shop

    @Environment(MarketplaceStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                about
                contactActions
                inventory
            }
            .padding(20)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(shop.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Pieces

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(.white.opacity(0.2))
                    Image(systemName: shop.symbolName)
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 72, height: 72)

                VStack(alignment: .leading, spacing: 4) {
                    Text(shop.name)
                        .font(.pukkaDisplay(.title2, weight: .bold))
                        .foregroundStyle(.white)
                    Text(shop.neighborhood)
                        .font(.pukkaBody(.subheadline, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                Spacer()
            }
            Text(shop.blurb)
                .font(.pukkaBody(.body))
                .foregroundStyle(.white.opacity(0.95))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [
                    Color(hex: shop.accentHex).opacity(0.95),
                    Color(hex: shop.accentHex).opacity(0.65)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: PukkaTheme.Radius.large, style: .continuous)
        )
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About")
                .font(.pukkaDisplay(.headline, weight: .semibold))
            Text(shop.about)
                .font(.pukkaBody(.body))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Contact actions
    //
    // Three optional tiles: call, website, directions. We only render
    // the ones that have data — empty fields are dropped rather than
    // showing greyed-out placeholders. The actionable-prompt line above
    // tells the user what they're being offered.

    @ViewBuilder
    private var contactActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Visit the shop or call ahead to confirm a pair.")
                .actionablePrompt()
            HStack(spacing: 10) {
                if let phone = shop.phone {
                    contactTile(
                        title: "Call",
                        subtitle: phone,
                        symbol: "phone.fill"
                    ) {
                        openPhone(phone)
                    }
                }
                if let website = shop.website {
                    contactTile(
                        title: "Website",
                        subtitle: website.host ?? "Open",
                        symbol: "safari.fill"
                    ) {
                        UIApplication.shared.open(website)
                    }
                }
                contactTile(
                    title: "Directions",
                    subtitle: shop.neighborhood,
                    symbol: "map.fill"
                ) {
                    openInMaps()
                }
            }
        }
    }

    private func contactTile(
        title: String,
        subtitle: String,
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            Haptics.impact(.light)
            action()
        }) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(PukkaTheme.accent)
                Text(title)
                    .font(.pukkaDisplay(.subheadline, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.pukkaBody(.caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .rect(cornerRadius: PukkaTheme.Radius.medium))
        .accessibilityLabel("\(title): \(subtitle)")
    }

    // MARK: - Inventory

    @ViewBuilder
    private var inventory: some View {
        let pairs = store.listings(for: shop)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Inventory")
                    .font(.pukkaDisplay(.title3, weight: .bold))
                Spacer()
                Text("\(pairs.count) pair\(pairs.count == 1 ? "" : "s")")
                    .font(.pukkaBody(.caption))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if pairs.isEmpty {
                ContentUnavailableView {
                    Label("Nothing listed yet", systemImage: "tray")
                } description: {
                    Text("Check back soon — shops update their consignment regularly.")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .glassCard(radius: PukkaTheme.Radius.medium)
            } else {
                VStack(spacing: 10) {
                    ForEach(pairs) { listing in
                        NavigationLink(value: listing) {
                            InventoryRow(listing: listing)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func openPhone(_ phone: String) {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        if let url = URL(string: "tel://\(digits)") {
            UIApplication.shared.open(url)
        }
    }

    private func openInMaps() {
        let q = shop.address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "http://maps.apple.com/?q=\(q)") {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - InventoryRow

private struct InventoryRow: View {
    let listing: Listing

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: PukkaTheme.Radius.small, style: .continuous)
                    .fill(PukkaTheme.accent.opacity(0.12))
                Image(systemName: listing.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(PukkaTheme.accent)
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(listing.brand)
                        .font(.pukkaBody(.caption2, weight: .bold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    if listing.pukkaVerified {
                        VerifiedPill(compact: true)
                    }
                }
                Text(listing.model)
                    .font(.pukkaDisplay(.subheadline, weight: .semibold))
                    .lineLimit(2)
                Text("Size \(listing.size) · \(listing.condition.displayName)")
                    .font(.pukkaBody(.caption))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Text(listing.priceText)
                .font(.pukkaDisplay(.headline, weight: .bold))
                .foregroundStyle(PukkaTheme.accent)
                .monospacedDigit()
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: PukkaTheme.Radius.medium))
    }
}

// MARK: - ListingDetailView
//
// Drilled into from any listing row or featured card. Shows the full
// listing with shop attribution and a "contact shop" CTA. Verified pairs
// surface the badge prominently as a trust anchor. Non-verified pairs
// surface an italic-Times caveat about confirming with the shop in
// person — exactly the "do this next" prompt the design system wants.

struct ListingDetailView: View {
    let listing: Listing

    @Environment(MarketplaceStore.self) private var store

    private var shop: Shop? { store.shop(for: listing) }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                hero
                attributes
                if let notes = listing.notes {
                    notesCard(notes)
                }
                if let shop {
                    shopCard(shop)
                }
                trustCallout
                Spacer(minLength: 12)
            }
            .padding(20)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(listing.model)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 16) {
            ZStack {
                LinearGradient(
                    colors: [
                        PukkaTheme.accent.opacity(0.85),
                        PukkaTheme.accent.opacity(0.45)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: listing.symbolName)
                    .font(.system(size: 96, weight: .regular))
                    .foregroundStyle(.white.opacity(0.9))
                if listing.pukkaVerified {
                    VStack {
                        HStack {
                            Spacer()
                            VerifiedPill().padding(12)
                        }
                        Spacer()
                    }
                }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: PukkaTheme.Radius.large, style: .continuous))

            VStack(spacing: 6) {
                Text(listing.brand)
                    .font(.pukkaBody(.subheadline, weight: .bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(listing.model)
                    .font(.pukkaDisplay(.title, weight: .bold))
                    .multilineTextAlignment(.center)
                if let color = listing.colorway {
                    Text(color)
                        .font(.pukkaBody(.subheadline))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Text(listing.priceText)
                    .font(.pukkaDisplay(.largeTitle, weight: .bold))
                    .foregroundStyle(PukkaTheme.accent)
                    .monospacedDigit()
                    .padding(.top, 6)
            }
        }
    }

    // MARK: - Attributes grid

    private var attributes: some View {
        let columns = [GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: columns, spacing: 10) {
            AttributeTile(label: "Size", value: listing.size, symbol: "ruler.fill")
            AttributeTile(
                label: "Condition",
                value: listing.condition.displayName,
                symbol: "sparkles"
            )
            if let year = listing.releaseYear {
                AttributeTile(
                    label: "Released",
                    value: String(year),
                    symbol: "calendar"
                )
            }
            AttributeTile(
                label: "Status",
                value: listing.pukkaVerified ? "Verified" : "Unverified",
                symbol: listing.pukkaVerified ? "checkmark.seal.fill" : "questionmark.seal"
            )
        }
    }

    // MARK: - Notes & shop card & trust callout

    private func notesCard(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Seller notes", systemImage: "text.bubble.fill")
                .font(.pukkaDisplay(.headline, weight: .semibold))
                .foregroundStyle(.primary)
            Text(notes)
                .font(.pukkaBody(.body))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassCard(radius: PukkaTheme.Radius.medium)
    }

    private func shopCard(_ shop: Shop) -> some View {
        NavigationLink(value: shop) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(Color(hex: shop.accentHex).opacity(0.18))
                    Image(systemName: shop.symbolName)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color(hex: shop.accentHex))
                }
                .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Listed at")
                        .font(.pukkaBody(.caption2, weight: .bold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(shop.name)
                        .font(.pukkaDisplay(.headline, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(shop.neighborhood)
                        .font(.pukkaBody(.caption))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: PukkaTheme.Radius.medium))
        }
        .buttonStyle(.plain)
    }

    /// The actionable-prompt line at the bottom. For verified pairs it
    /// reassures; for unverified pairs it gently nudges the buyer to
    /// double-check on-site. Either way, italic Times is the design
    /// system's "next action" signal.
    private var trustCallout: some View {
        HStack(spacing: 10) {
            Image(systemName: listing.pukkaVerified ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(listing.pukkaVerified ? PukkaTheme.accent : .pukkaInconclusive)
            Text(
                listing.pukkaVerified
                    ? "This pair has been scanned and verified on a Pukka device — buy with confidence."
                    : "Confirm authenticity with the shop in person, or ask them to scan with Pukka first."
            )
            .actionablePrompt(
                tint: listing.pukkaVerified ? PukkaTheme.accent : .pukkaInconclusive
            )
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(
            radius: PukkaTheme.Radius.medium,
            tint: listing.pukkaVerified ? PukkaTheme.accent : .pukkaInconclusive
        )
    }
}

// MARK: - AttributeTile

private struct AttributeTile: View {
    let label: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(PukkaTheme.accent)
                .frame(width: 32, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.pukkaBody(.caption2, weight: .bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(value)
                    .font(.pukkaDisplay(.subheadline, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: PukkaTheme.Radius.medium))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}
