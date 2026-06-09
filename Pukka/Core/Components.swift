import SwiftUI

// The redesigned component layer is much smaller. Liquid Glass and the new
// SwiftUI button styles cover most of what `PukkaButton` and `PukkaCard`
// used to do — applying a custom material, drawing a border, animating a
// press, fading on disable. We let the system handle all of that and keep
// only the components that express something specific to Pukka:
//
//   - StateBadge        — phase chip ("Capturing", "Authenticating")
//   - PulsingRing       — concentric rings around the central scan orb
//   - VerdictIcon       — oversized result icon with the bounce stamp
//   - ScanRowView       — the recent-scan list row (used by Home and History)
//   - VerdictGlyph      — small circular glyph used inside ScanRowView
//   - glassCard helper  — concentric-radius wrapper around .glassEffect for
//                         the few surfaces that aren't already inside a Form
//                         or a system list

// MARK: - StateBadge

/// Small status chip that names the current scan phase. Always rendered as
/// a Liquid Glass capsule tinted with the phase color so the chip lifts
/// cleanly off whatever's behind it (camera preview, gradient, list).
struct StateBadge: View {
    let text: String
    let tint: Color
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
            }
            Text(text)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.5)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .foregroundStyle(tint)
        // Tinted glass capsule. The system handles contrast, depth, and dark
        // mode — we just say "make this glass tinted with the phase color."
        .glassEffect(.regular.tint(tint.opacity(0.18)), in: .capsule)
        .accessibilityLabel(text)
    }
}

// MARK: - PulsingRing

/// Three concentric rings staggered for a radar feel. The new design system
/// rewards concentric shapes, so we lean into it: equal stroke width, equal
/// gap, scaling outward at staggered intervals. Under Reduce Motion the
/// rings sit static at their base size — same shape, no animation.
struct PulsingRing: View {
    var color: Color
    var size: CGFloat = 240

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animating = false

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .stroke(color.opacity(0.4 - Double(i) * 0.1), lineWidth: 2)
                    .frame(width: size, height: size)
                    .scaleEffect(animating && !reduceMotion ? 1.35 : 0.9)
                    .opacity(animating && !reduceMotion ? 0.0 : 0.8)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeOut(duration: 2.0)
                                .repeatForever(autoreverses: false)
                                .delay(Double(i) * 0.6),
                        value: animating
                    )
            }
        }
        .onAppear { animating = true }
        .accessibilityHidden(true)
    }
}

// MARK: - VerdictIcon

/// Oversized result icon. Springs in on appear, then plays a one-shot
/// `.symbolEffect(.bounce)` after the scale settles — the secondary "stamp"
/// motion that makes the verdict feel committed instead of just placed.
/// Reduce Motion automatically suppresses both animations.
struct VerdictIcon: View {
    let systemName: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var stamp = 0

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 120, weight: .bold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.12), radius: 24, y: 10)
            .scaleEffect(appeared ? 1.0 : 0.6)
            .opacity(appeared ? 1.0 : 0.0)
            .symbolEffect(.bounce, options: .nonRepeating, value: stamp)
            .onAppear {
                withAnimation(reduceMotion ? .linear(duration: 0.3) : .spring(response: 0.6, dampingFraction: 0.55)) {
                    appeared = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    stamp = 1
                }
            }
    }
}

// MARK: - VerdictGlyph

/// 44pt circular glyph keyed to the verdict color. Used inside list rows on
/// Home and History. Same silhouette across all three verdicts; only the
/// glyph and tint change.
struct VerdictGlyph: View {
    let verdict: Verdict
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle()
                .fill(verdict.color.opacity(0.15))
            Image(systemName: verdict.symbolName)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(verdict.color)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - ScanRowView

/// The row presented for a single ScanRecord. Rendered inside Home (recent)
/// and History (full list). Stays as a plain HStack — the surrounding glass
/// container or List handles the row chrome and selection feedback.
struct ScanRowView: View {
    let record: ScanRecord

    var body: some View {
        HStack(spacing: 14) {
            VerdictGlyph(verdict: record.result.verdict)

            VStack(alignment: .leading, spacing: 2) {
                Text(record.result.detectedModel ?? record.result.verdict.displayName)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(record.timestamp.formatted(.relative(presentation: .named)))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            confidenceBadge
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(record.result.verdict.displayName), " +
            "\(Int(record.result.confidence * 100)) percent confidence, " +
            "\(record.timestamp.formatted(date: .abbreviated, time: .shortened))"
        )
    }

    private var confidenceBadge: some View {
        Text("\(Int(record.result.confidence * 100))%")
            .font(.system(.caption, design: .rounded, weight: .bold))
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .foregroundStyle(record.result.verdict.color)
            .glassEffect(
                .regular.tint(record.result.verdict.color.opacity(0.15)),
                in: .capsule
            )
    }
}

// MARK: - SpectralBars

/// Six (or eight) live channel bars drawn from a scan's spectral fingerprint.
/// Heights scale against the largest measured value in the set. Ported from the
/// demo build's `SpectralBars`, now driven by the real `SpectralChannel` values
/// the Pi reports rather than scripted numbers.
struct SpectralBars: View {
    let channels: [SpectralChannel]
    var animate: Bool = true

    @State private var grown = false

    private var peak: Double { channels.map(\.measured).max() ?? 1 }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(channels) { ch in
                    VStack(spacing: 5) {
                        Spacer(minLength: 0)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [PukkaTheme.accent, Color(hex: 0x7B7AE6)],
                                    startPoint: .bottom, endPoint: .top
                                )
                            )
                            .frame(height: max(4, (grown || !animate ? ch.fill(max: peak) : 0.04) * (h - 18)))
                        Text(ch.symbol)
                            .font(.system(.caption2, design: .rounded, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.7)) { grown = true }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - SensorReadingsView

/// The "actual readings" panel. Renders a live `ScanResult`'s sensor fingerprint
/// — the raw spectral reflectance per channel and the load-cell weight — as the
/// breakdown cards the demo build introduced, but populated from whatever the Pi
/// measured on this scan instead of scripted deck values.
///
/// Colors are semantic (`.primary` / `.secondary`) so the same view reads
/// correctly on the dark scan-flow result screen (which forces dark mode) and on
/// the system-backed History detail screen.
struct SensorReadingsView: View {
    let weightGrams: Double?
    let spectralBands: [Double]?
    var materialSpectra: [String: [Double]]? = nil

    private var initialChannels: [SpectralChannel] {
        SpectralReadings.channels(from: spectralBands ?? [])
    }

    private var orderedMaterialSpectra: [(MaterialScanTarget, [SpectralChannel])] {
        let spectra = materialSpectra ?? [:]
        return MaterialScanTarget.allCases.compactMap { target in
            guard let bands = spectra[target.rawValue], !bands.isEmpty else { return nil }
            return (target, SpectralReadings.channels(from: bands))
        }
    }

    /// True when there's at least one reading to show — callers gate the whole
    /// panel (and any "Show breakdown" disclosure) on this.
    static func hasReadings(
        weightGrams: Double?,
        spectralBands: [Double]?,
        materialSpectra: [String: [Double]]? = nil
    ) -> Bool {
        let hasMaterialSpectra = materialSpectra?.values.contains { !$0.isEmpty } == true
        return (spectralBands?.isEmpty == false) || hasMaterialSpectra || weightGrams != nil
    }

    var body: some View {
        VStack(spacing: 14) {
            if !initialChannels.isEmpty {
                spectralCard(
                    title: "Initial spectral reading",
                    subtitle: "Captured at the start of the scan.",
                    channels: initialChannels
                )
            }
            if !orderedMaterialSpectra.isEmpty {
                materialSpectraSection
            }
            if let weightGrams { weightCard(weightGrams) }
        }
    }

    // MARK: Spectral

    private var materialSpectraSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Material spectral readings")
                .font(.pukkaDisplay(.headline, weight: .semibold))
                .foregroundStyle(.primary)
            Text("These are the three readings used for the real-vs-fake material comparison.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)

            ForEach(orderedMaterialSpectra.indices, id: \.self) { index in
                let target = orderedMaterialSpectra[index].0
                let channels = orderedMaterialSpectra[index].1
                spectralCard(
                    title: target.displayName,
                    subtitle: "Live material scan",
                    channels: channels
                )
            }
        }
    }

    private func spectralCard(title: String, subtitle: String?, channels: [SpectralChannel]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.pukkaDisplay(.headline, weight: .semibold))
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            SpectralBars(channels: channels)
                .frame(height: 70)

            // Column header
            HStack {
                Text("Channel").frame(maxWidth: .infinity, alignment: .leading)
                Text("Measured").frame(width: 110, alignment: .trailing)
            }
            .font(.system(.caption, design: .rounded, weight: .semibold))
            .foregroundStyle(.secondary)

            ForEach(channels) { ch in
                HStack {
                    Text("\(ch.symbol) · \(ch.label)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(.primary)
                    Text(Self.fmt(ch.measured))
                        .frame(width: 110, alignment: .trailing)
                        .foregroundStyle(.primary)
                }
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .monospacedDigit()
            }

            Divider().overlay(.secondary.opacity(0.3))

            HStack {
                Text("Total").frame(maxWidth: .infinity, alignment: .leading)
                Text(Self.fmt(channels.reduce(0) { $0 + $1.measured }))
                    .frame(width: 110, alignment: .trailing)
            }
            .font(.system(.footnote, design: .rounded, weight: .bold))
            .foregroundStyle(.primary)
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard(radius: PukkaTheme.Radius.large)
    }

    // MARK: Weight

    private func weightCard(_ grams: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Weight scale — load cells")
                .font(.pukkaDisplay(.headline, weight: .semibold))
                .foregroundStyle(.primary)

            HStack {
                Text("Total weight")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(.primary)
                Text(String(format: "%.1f g", grams))
                    .frame(width: 110, alignment: .trailing)
                    .foregroundStyle(.primary)
            }
            .font(.system(.footnote, design: .rounded, weight: .bold))
            .monospacedDigit()

            Text("Summed across the heel and toe load cells.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard(radius: PukkaTheme.Radius.large)
    }

    // MARK: Helpers

    private static func fmt(_ v: Double) -> String { String(format: "%.2f", v) }
}

// MARK: - glassCard modifier

extension View {
    /// Wraps a view in a concentric Liquid Glass surface. Use this for the
    /// few hero panels that don't already live inside a Form or List — those
    /// already get their own backgrounds from the system.
    ///
    /// `radius` defaults to `medium` (20pt) which nests cleanly inside a
    /// `large` (28pt) container with 8pt of padding.
    func glassCard(
        radius: CGFloat = PukkaTheme.Radius.medium,
        tint: Color? = nil
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let glass: Glass = tint.map { .regular.tint($0.opacity(0.15)) } ?? .regular
        return self
            .glassEffect(glass, in: shape)
            // Glass already implies a soft edge but a 0.5pt hairline gives
            // the boundary a clean read on busy backgrounds.
            .overlay(
                shape.strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.5)
            )
    }
}
