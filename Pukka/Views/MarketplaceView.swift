import SwiftUI

// MARK: - MarketplaceView
//
// The Shop tab. Browse-only marketplace where buyers can see what local
// consignment shops are listing. Listings carry a Pukka-verified badge
// when the shop has scanned the pair on the device — the trust signal
// that ties the marketplace back to the device.
//
// Today every listing is read-only. Tapping through to a listing reveals
// shop contact info and a "contact shop" CTA. Full in-app checkout is a
// later phase (see README — "What's missing intentionally").
//
// Information architecture:
//
//   - Featured carousel at the top: verified pairs across every shop,
//     sorted by price descending so headline grails surface first.
//
//   - "Shops near you" section: one card per shop. Each card is its own
//     drill-down to a shop detail screen with the full inventory.
//
//   - "All listings" list at the bottom: filterable by verified-only and
//     searchable by brand/model. Times New Roman descriptions, Poppins
//     titles, italic-Times CTAs.

struct MarketplaceView: View {
    @Environment(MarketplaceStore.self) private var store

    @State private var query = ""
    @State private var verifiedOnly = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    introCopy
                    featuredSection
                    shopsSection
                    allListingsSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationTitle("Shop")
            .searchable(text: $query, prompt: "Search brand or model")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    filterMenu
                }
            }
            .navigationDestination(for: Shop.self) { shop in
                ShopDetailView(shop: shop)
            }
            .navigationDestination(for: Listing.self) { listing in
                ListingDetailView(listing: listing)
            }
        }
    }

    // MARK: - Intro copy
    //
    // Title + an italic Times line that names the affordance. This is
    // the "do this next" prompt for the whole tab, which is exactly when
    // the actionable-prompt style should fire.

    private var introCopy: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Local shops")
                .font(.pukkaDisplay(.largeTitle, weight: .bold))
                .foregroundStyle(.primary)
            Text("Browse pairs from consignment shops near you — verified first.")
                .actionablePrompt()
        }
        .padding(.top, 4)
    }

    // MARK: - Featured

    @ViewBuilder
    private var featuredSection: some View {
        if !store.featuredListings.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Featured", caption: "Pukka-verified pairs")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(store.featuredListings) { listing in
                            NavigationLink(value: listing) {
                                FeaturedCard(
                                    listing: listing,
                                    shop: store.shop(for: listing)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Shops

    private var shopsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Shops near you", caption: "\(store.shops.count) total")
            VStack(spacing: 10) {
                ForEach(store.shops) { shop in
                    NavigationLink(value: shop) {
                        ShopRow(shop: shop, listingCount: store.listings(for: shop).count)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - All listings

    @ViewBuilder
    private var allListingsSection: some View {
        let filtered = filteredListings
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(
                "All listings",
                caption: "\(filtered.count) match\(filtered.count == 1 ? "" : "es")"
            )
            if filtered.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .glassCard(radius: PukkaTheme.Radius.medium)
            } else {
                VStack(spacing: 10) {
                    ForEach(filtered) { listing in
                        NavigationLink(value: listing) {
                            ListingRow(
                                listing: listing,
                                shopName: store.shop(for: listing)?.name ?? ""
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var filteredListings: [Listing] {
        store.listings.filter { listing in
            if verifiedOnly && !listing.pukkaVerified { return false }
            guard !query.isEmpty else { return true }
            let needle = query.lowercased()
            return listing.brand.lowercased().contains(needle)
                || listing.model.lowercased().contains(needle)
                || (listing.colorway?.lowercased().contains(needle) ?? false)
        }
    }

    private var filterMenu: some View {
        Menu {
            Toggle("Verified only", isOn: $verifiedOnly)
        } label: {
            Image(systemName: verifiedOnly
                  ? "checkmark.seal.fill"
                  : "line.3.horizontal.decrease.circle")
                .foregroundStyle(verifiedOnly ? PukkaTheme.accent : .primary)
                .accessibilityLabel(verifiedOnly ? "Filter: verified only" : "Filter")
        }
    }

    // MARK: - Section title helper

    private func sectionTitle(_ title: String, caption: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.pukkaDisplay(.title3, weight: .bold))
            Spacer()
            if let caption {
                Text(caption)
                    .font(.pukkaBody(.caption))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

// MARK: - FeaturedCard

private struct FeaturedCard: View {
    let listing: Listing
    let shop: Shop?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Tinted hero with the listing's shop accent. SF Symbol acts
            // as the placeholder until we add real photo storage to the
            // listing model.
            ZStack {
                LinearGradient(
                    colors: [
                        Color(hex: shop?.accentHex ?? 0x24C16D).opacity(0.85),
                        Color(hex: shop?.accentHex ?? 0x24C16D).opacity(0.55)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: listing.symbolName)
                    .font(.system(size: 64, weight: .regular))
                    .foregroundStyle(.white.opacity(0.85))
                if listing.pukkaVerified {
                    VStack {
                        HStack {
                            Spacer()
                            VerifiedPill()
                                .padding(10)
                        }
                        Spacer()
                    }
                }
            }
            .frame(width: 220, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: PukkaTheme.Radius.medium, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(listing.brand)
                    .font(.pukkaBody(.caption, weight: .bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(listing.model)
                    .font(.pukkaDisplay(.headline, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(alignment: .firstTextBaseline) {
                    Text(listing.priceText)
                        .font(.pukkaDisplay(.title3, weight: .bold))
                        .foregroundStyle(PukkaTheme.accent)
                    Spacer()
                    Text("Size \(listing.size)")
                        .font(.pukkaBody(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 220, alignment: .leading)
        }
        .padding(10)
        .glassCard(radius: PukkaTheme.Radius.large)
    }
}

// MARK: - ShopRow

private struct ShopRow: View {
    let shop: Shop
    let listingCount: Int

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Color(hex: shop.accentHex).opacity(0.18))
                Image(systemName: shop.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color(hex: shop.accentHex))
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 4) {
                Text(shop.name)
                    .font(.pukkaDisplay(.headline, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(shop.neighborhood)
                    .font(.pukkaBody(.caption))
                    .foregroundStyle(.secondary)
                Text(shop.blurb)
                    .font(.pukkaBody(.footnote))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                Text("\(listingCount)")
                    .font(.pukkaDisplay(.title3, weight: .bold))
                    .foregroundStyle(PukkaTheme.accent)
                    .monospacedDigit()
                Text(listingCount == 1 ? "pair" : "pairs")
                    .font(.pukkaBody(.caption2))
                    .foregroundStyle(.secondary)
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: PukkaTheme.Radius.medium))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(shop.name) in \(shop.neighborhood), \(listingCount) listings")
    }
}

// MARK: - ListingRow

private struct ListingRow: View {
    let listing: Listing
    let shopName: String

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: PukkaTheme.Radius.small, style: .continuous)
                    .fill(PukkaTheme.accent.opacity(0.12))
                Image(systemName: listing.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(PukkaTheme.accent)
            }
            .frame(width: 56, height: 56)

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
                    .foregroundStyle(.primary)
                HStack(spacing: 6) {
                    Text("Size \(listing.size)")
                    Text("·")
                    Text(listing.condition.displayName)
                    Text("·")
                    Text(shopName)
                        .lineLimit(1)
                }
                .font(.pukkaBody(.caption))
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Text(listing.priceText)
                .font(.pukkaDisplay(.headline, weight: .bold))
                .foregroundStyle(PukkaTheme.accent)
                .monospacedDigit()
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: PukkaTheme.Radius.medium))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(listing.brand) \(listing.model), size \(listing.size), " +
            "\(listing.condition.displayName), \(listing.priceText), at \(shopName)" +
            (listing.pukkaVerified ? ", Pukka verified" : "")
        )
    }
}

// MARK: - VerifiedPill

/// Tiny chip used wherever we want to surface "this pair has been
/// authenticated on a Pukka scanner." Two sizes: full (used on cards and
/// detail screens) and compact (used inline next to brand labels in
/// dense rows).

struct VerifiedPill: View {
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.seal.fill")
                .font(compact ? .caption2.weight(.bold) : .caption.weight(.bold))
            if !compact {
                Text("Pukka verified")
                    .font(.pukkaDisplay(.caption2, weight: .bold))
                    .textCase(.uppercase)
            }
        }
        .padding(.horizontal, compact ? 5 : 8)
        .padding(.vertical, compact ? 3 : 4)
        .foregroundStyle(PukkaTheme.accent)
        .background(PukkaTheme.accentMuted, in: .capsule)
        .accessibilityLabel("Pukka verified")
    }
}
