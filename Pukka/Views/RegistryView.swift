import SwiftUI

// RegistryView is the Registry tab — the visible "database of shoes". Resellers
// see every authenticated pair in the catalog, their own contribution tier
// (the incentive), and a prominent button to register a new pair. Tapping a
// pair opens its detail + certificate (the insurance).
struct RegistryView: View {
    @Environment(CatalogStore.self) private var store
    @Environment(AuthService.self) private var auth

    @State private var showingAddShoe = false
    @State private var query = ""

    private var filtered: [ShoeEntry] {
        let q = query.trimmed.lowercased()
        guard !q.isEmpty else { return store.shoes }
        return store.shoes.filter {
            [$0.brand, $0.model, $0.colorway ?? "", $0.styleCode ?? ""]
                .joined(separator: " ").lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    statsHeader
                    addButton

                    if store.shoes.isEmpty {
                        emptyState
                    } else {
                        shoeList
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationTitle("Registry")
            .searchable(text: $query, prompt: "Search brand, model, SKU")
            .navigationDestination(for: ShoeEntry.self) { ShoeDetailView(shoe: $0) }
            .sheet(isPresented: $showingAddShoe) {
                AddShoeView()
            }
            .refreshable { await store.refresh() }
            .task { await store.refresh() }
        }
    }

    // MARK: - Stats header (the incentive)

    private var statsHeader: some View {
        let mine = store.stats?.contributors.first { $0.name == auth.user?.displayName }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(PukkaTheme.accent)
                Text("Verified database")
                    .font(.pukkaDisplay(.title3))
                Spacer()
            }

            HStack(spacing: 12) {
                statTile(value: "\(store.stats?.totalShoes ?? store.shoes.count)", label: "Pairs in database")
                statTile(value: mine?.tier ?? "Bronze", label: "Your tier")
                statTile(value: "\(mine?.count ?? 0)", label: "You added")
            }

            Text("Every pair you add becomes a verified reference and earns a certificate. Build your tier as you contribute.")
                .font(.pukkaBody(.footnote))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard(radius: PukkaTheme.Radius.large, tint: PukkaTheme.accent)
    }

    private func statTile(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.pukkaDisplay(.title2))
                .foregroundStyle(PukkaTheme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .glassCard(radius: PukkaTheme.Radius.medium)
    }

    // MARK: - Add button

    private var addButton: some View {
        Button {
            showingAddShoe = true
            Haptics.impact(.light)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2.weight(.semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add a shoe")
                        .font(.pukkaDisplay(.headline, weight: .semibold))
                    Text("Register an authenticated pair.")
                        .actionablePrompt(style: .caption)
                }
                Spacer()
                Image(systemName: "arrow.right")
                    .font(.headline.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .glassEffect(
            .regular.tint(PukkaTheme.accent.opacity(0.85)).interactive(),
            in: .rect(cornerRadius: PukkaTheme.Radius.large)
        )
        .accessibilityLabel("Add a shoe to the database")
    }

    // MARK: - List

    private var shoeList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(filtered.count) pair\(filtered.count == 1 ? "" : "s")")
                    .font(.pukkaDisplay(.headline))
                Spacer()
            }
            ForEach(filtered) { shoe in
                NavigationLink(value: shoe) {
                    ShoeCardView(shoe: shoe)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No shoes yet", systemImage: "square.stack.3d.up.slash")
        } description: {
            Text("Register your first authenticated pair to start the database.")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .glassCard(radius: PukkaTheme.Radius.medium)
    }
}

// MARK: - ShoeCardView

struct ShoeCardView: View {
    let shoe: ShoeEntry

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: PukkaTheme.Radius.small, style: .continuous)
                    .fill(PukkaTheme.accent.opacity(0.12))
                Image(systemName: "shoeprints.fill")
                    .font(.title2)
                    .foregroundStyle(PukkaTheme.accent)
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 3) {
                Text(shoe.title)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text([shoe.colorway, shoe.sizeUS.map { "US \($0)" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if shoe.verified {
                        Label("Verified", systemImage: "checkmark.seal.fill")
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(PukkaTheme.accent)
                    }
                    Text(shoe.valueText)
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: PukkaTheme.Radius.medium)
    }
}
