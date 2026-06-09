import SwiftUI

// ShoeDetailView shows one registered pair from the database: its identity,
// declared value, sensor fingerprint, and its Authenticity Certificate (the
// insurance), which it fetches from the catalog.
struct ShoeDetailView: View {
    @Environment(CatalogStore.self) private var store
    let shoe: ShoeEntry

    @State private var certificate: Certificate?
    @State private var loadingCert = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                detailsCard

                Text("Authenticity Certificate")
                    .font(.pukkaDisplay(.title3))
                    .padding(.top, 4)

                if let certificate {
                    CertificateCardView(certificate: certificate, shoe: shoe)
                } else if loadingCert {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
                } else {
                    Text("No certificate found for this pair.")
                        .font(.pukkaBody(.footnote))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .navigationTitle(shoe.brand)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadCertificate() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(shoe.title)
                    .font(.pukkaDisplay(.title2))
                Spacer()
                if shoe.verified {
                    StateBadge(text: "Verified", tint: PukkaTheme.accent, systemImage: "checkmark.seal.fill")
                }
            }
            if let colorway = shoe.colorway {
                Text(colorway).font(.pukkaBody(.body)).foregroundStyle(.secondary)
            }
        }
    }

    private var detailsCard: some View {
        VStack(spacing: 0) {
            detailRow("Style code", shoe.styleCode ?? "—")
            Divider()
            detailRow("Size", shoe.sizeUS.map { "US \($0)" } ?? "—")
            Divider()
            detailRow("Condition", shoe.conditionDisplay)
            Divider()
            detailRow("Declared value", shoe.valueText)
            Divider()
            detailRow("Weight", shoe.weightGrams.map { "\($0.formatted()) g" } ?? "—")
            if let bands = shoe.spectralBands, !bands.isEmpty {
                Divider()
                detailRow("Spectral", bands.map { String(format: "%.2f", $0) }.joined(separator: " "))
            }
            Divider()
            detailRow("Registered by", shoe.registrantName)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .glassCard(radius: PukkaTheme.Radius.medium)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .font(.system(.subheadline, design: .rounded))
        .padding(.vertical, 12)
    }

    private func loadCertificate() async {
        loadingCert = true
        defer { loadingCert = false }
        certificate = try? await store.certificate(for: shoe)
    }
}

// MARK: - CertificateCardView
//
// The shareable insurance artifact. Shown on the add-shoe success screen and in
// the shoe detail. The verification hash + coverage statement are the proof a
// buyer can trust.

struct CertificateCardView: View {
    let certificate: Certificate
    let shoe: ShoeEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(PukkaTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pukka Authenticity")
                        .font(.pukkaDisplay(.headline, weight: .semibold))
                    Text(certificate.certNumber)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(certificate.status.capitalized)
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .foregroundStyle(PukkaTheme.accent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .glassEffect(.regular.tint(PukkaTheme.accent.opacity(0.18)), in: .capsule)
            }

            Text(certificate.coverageStatement)
                .font(.pukkaBody(.footnote))
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                certRow("Pair", shoe.title)
                certRow("Coverage", certificate.coverageText)
                certRow("Issued", certificate.issuedAt.formatted(date: .abbreviated, time: .omitted))
                certRow("Expires", certificate.expiresAt.formatted(date: .abbreviated, time: .omitted))
                certRow("Registrant", certificate.registrant)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Verification hash")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(certificate.verificationHash)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            ShareLink(item: shareText) {
                Label("Share certificate", systemImage: "square.and.arrow.up")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
        }
        .padding(18)
        .glassCard(radius: PukkaTheme.Radius.large, tint: PukkaTheme.accent)
    }

    private func certRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium).multilineTextAlignment(.trailing)
        }
        .font(.system(.subheadline, design: .rounded))
    }

    private var shareText: String {
        """
        Pukka Authenticity Certificate
        \(certificate.certNumber)
        \(shoe.title)\(shoe.styleCode.map { " (\($0))" } ?? "")
        Coverage: \(certificate.coverageText)
        Registered by \(certificate.registrant)
        Verify: \(certificate.verificationHash)
        """
    }
}
