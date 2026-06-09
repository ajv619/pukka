import SwiftUI

// ScanFlowView is the full-screen modal that drives the scan: connecting,
// capturing, authenticating, result, failed.
//
// The redesign collapses the old approach (a different gradient for each
// phase, with full-bleed cross-fades between them) into a single architecture:
//
//   - One central "scan orb" — a Liquid Glass circle that persists across
//     every phase. Its tint and inner content morph as the phase changes.
//     Continuity is the WWDC25 word for this: the user anchors on a single
//     fluid object, and it transforms in place rather than getting replaced.
//
//   - One concentric progress ring around the orb. Same shape for capturing
//     and authenticating — only the tint changes. Per the new design system:
//     "use fixed, capsule, or concentric shapes to keep components aligned
//     with the system's rhythm."
//
//   - One subtle phase wash on the background. Replaces the heavy six-color
//     full-bleed gradients of the old version. Glass already gives us
//     atmosphere — the wash just nudges the mood per phase.
//
//   - One GlassEffectContainer scoping the orb and ring so their glass edges
//     blend cleanly across the morph.

struct ScanFlowView: View {
    @Environment(ScanCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            background
                .ignoresSafeArea()

            content
                .padding(.horizontal, 20)
                .padding(.bottom, 32)

            closeButton
        }
        // Full-screen layouts with progress rails and centered hero icons
        // can't absorb AX4/AX5 sizes without overlap. Clamp at accessibility3.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .preferredColorScheme(.dark)  // glass + tinted phase wash reads strongest on dark
    }

    // MARK: - Background wash

    /// Subtle tinted gradient nudged toward the phase color. The system handles
    /// most of the depth via glass; this layer just sets the mood.
    private var background: some View {
        let tint = phaseTint
        return LinearGradient(
            colors: [
                tint.opacity(0.55),
                tint.opacity(0.25),
                Color(hex: 0x0E0E10)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .animation(.smooth(duration: 0.6), value: phaseID)
    }

    // MARK: - Content router

    @ViewBuilder
    private var content: some View {
        VStack {
            Spacer()
            phaseSpecificView
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var phaseSpecificView: some View {
        switch coordinator.phase {
        case .idle, .connecting:
            ScanStageView(
                tint: PukkaTheme.accent,
                badge: ("Connecting", "wifi"),
                headline: "Finding your Pukka",
                supporting: nil,
                symbol: "dot.radiowaves.left.and.right",
                progress: nil
            )
        case .capturing(let progress):
            ScanStageView(
                tint: Color(hex: 0xFF6B6B),
                badge: ("Capturing", "camera.fill"),
                headline: "Hold steady",
                supporting: "We're taking reference photos.",
                symbol: "camera.aperture",
                symbolEffect: .variableColor,
                progress: progress
            )
        case .materialPrompt(let material):
            ScanStageView(
                tint: Color(hex: 0x1FBF75),
                badge: ("Material", "wave.3.right.circle.fill"),
                headline: "Scan \(material.displayName)",
                supporting: material.prompt,
                symbol: "wave.3.right.circle.fill",
                progress: nil,
                primaryActionTitle: "Scan \(material.displayName)"
            ) {
                coordinator.confirmMaterialReady()
            }
        case .materialScanning(let material, let progress):
            ScanStageView(
                tint: Color(hex: 0x1FBF75),
                badge: ("Material", "wave.3.right.circle.fill"),
                headline: "Reading \(material.displayName)",
                supporting: "Hold the sensor still on the \(material.shortName) material.",
                symbol: "wave.3.right.circle.fill",
                symbolEffect: .pulse,
                progress: progress
            )
        case .authenticating(let progress):
            ScanStageView(
                tint: Color(hex: 0x7B7AE6),
                badge: ("Authenticating", "sparkles"),
                headline: "Checking every detail",
                supporting: "Stitching, materials, logo, silhouette.",
                symbol: "sparkles",
                symbolEffect: .pulse,
                progress: progress
            )
        case .result(let result):
            ResultView(result: result, onDismiss: onDismiss, onRescan: rescan)
        case .failed(let error):
            FailureView(error: error, onRetry: rescan, onDismiss: onDismiss)
        }
    }

    // MARK: - Close button

    private var closeButton: some View {
        VStack {
            HStack {
                Button {
                    coordinator.cancel()
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Close scan")
                .accessibilityHint("Cancels the current scan and returns home")
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            Spacer()
        }
    }

    // MARK: - Phase metadata

    private var phaseTint: Color {
        switch coordinator.phase {
        case .idle, .connecting:    return PukkaTheme.accent
        case .capturing:            return Color(hex: 0xFF6B6B)
        case .materialPrompt,
             .materialScanning:     return Color(hex: 0x1FBF75)
        case .authenticating:       return Color(hex: 0x7B7AE6)
        case .result(let result):   return result.verdict.color
        case .failed:               return Color(hex: 0x4a4a4a)
        }
    }

    private var phaseID: Int {
        switch coordinator.phase {
        case .idle:             return 0
        case .connecting:       return 1
        case .capturing:        return 2
        case .materialPrompt:   return 3
        case .materialScanning: return 4
        case .authenticating:   return 5
        case .result:           return 6
        case .failed:           return 7
        }
    }

    private func rescan() {
        coordinator.reset()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            coordinator.startScan()
        }
    }
}

// MARK: - ScanStageView
//
// One view used for connecting / capturing / authenticating. The orb stays
// the same size across all three; only the tint, inner symbol, and progress
// ring change. That continuity is what the WWDC25 video calls out: "users
// anchor on a single object, and it transforms in place."

private struct ScanStageView: View {
    let tint: Color
    let badge: (text: String, icon: String)
    let headline: String
    let supporting: String?
    let symbol: String
    var symbolEffect: SymbolEffectKind = .none
    let progress: Double?
    var primaryActionTitle: String? = nil
    var primaryAction: (() -> Void)? = nil

    enum SymbolEffectKind {
        case none, variableColor, pulse
    }

    var body: some View {
        VStack(spacing: 28) {
            // Glass orb + concentric progress ring + soft pulsing rings
            // grouped in one container so their edges blend.
            GlassEffectContainer(spacing: 0) {
                ZStack {
                    PulsingRing(color: .white, size: 280)

                    // Concentric progress ring. Sits between the pulse rings
                    // and the glass orb so the visual hierarchy reads
                    // outside → inside: ambient → progress → content.
                    if let progress {
                        Circle()
                            .trim(from: 0, to: max(0.001, progress))
                            .stroke(.white, style: .init(lineWidth: 4, lineCap: .round))
                            .frame(width: 220, height: 220)
                            .rotationEffect(.degrees(-90))
                            .animation(.smooth(duration: 0.25), value: progress)
                    }

                    // The orb. Tinted glass keeps the phase color present
                    // without drowning the inner symbol.
                    Image(systemName: symbol)
                        .font(.system(size: 72, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 180, height: 180)
                        .glassEffect(
                            .regular.tint(tint.opacity(0.55)),
                            in: .circle
                        )
                        .modifier(SymbolEffectModifier(kind: symbolEffect))
                }
            }

            VStack(spacing: 10) {
                StateBadge(text: badge.text, tint: .white, systemImage: badge.icon)
                Text(headline)
                    .font(.pukkaDisplay(.title))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                if let supporting {
                    Text(supporting)
                        .font(.system(.body, design: .rounded, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                if let primaryActionTitle, let primaryAction {
                    Button {
                        primaryAction()
                    } label: {
                        Label(primaryActionTitle, systemImage: "wave.3.right")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .frame(maxWidth: 280)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(.white)
                    .foregroundStyle(.black)
                    .padding(.top, 14)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        var parts = ["\(badge.text). \(headline)."]
        if let progress {
            parts.append("\(Int(progress * 100)) percent complete.")
        }
        if let supporting {
            parts.append(supporting)
        }
        return parts.joined(separator: " ")
    }
}

/// Wraps the per-phase symbol effect so the call site stays declarative.
/// `@ViewBuilder` here is load-bearing — without it the switch returns
/// three different concrete `some View` types and won't type-check.
private struct SymbolEffectModifier: ViewModifier {
    let kind: ScanStageView.SymbolEffectKind

    @ViewBuilder
    func body(content: Content) -> some View {
        switch kind {
        case .none:
            content
        case .variableColor:
            content.symbolEffect(.variableColor.iterative, options: .repeating)
        case .pulse:
            content.symbolEffect(.pulse, options: .repeating)
        }
    }
}

// MARK: - Result

struct ResultView: View {
    let result: ScanResult
    let onDismiss: () -> Void
    let onRescan: () -> Void

    @State private var showDetails = false

    private var hasReadings: Bool {
        SensorReadingsView.hasReadings(
            weightGrams: result.weightGrams,
            spectralBands: result.spectralBands,
            materialSpectra: result.materialSpectra
        )
    }

    /// Breakdown exists when there's something to reveal: notes, or the actual
    /// sensor readings the Pi sent back with the verdict.
    private var hasBreakdown: Bool {
        result.notes != nil || hasReadings
    }

    private var subtitle: String? {
        let joined = [result.detectedBrand, result.detectedModel]
            .compactMap { $0 }
            .joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VerdictIcon(systemName: result.verdict.symbolName)

                VStack(spacing: 10) {
                    StateBadge(text: result.verdict.displayName, tint: .white)
                    Text(result.verdict.heroHeadline)
                        .font(.pukkaDisplay(.largeTitle))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 6) {
                        Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                        Text("\(Int(result.confidence * 100))% confidence")
                    }
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))

                    if let subtitle {
                        Text(subtitle)
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                }

                if hasBreakdown {
                    breakdownDisclosure
                }

                actions
            }
            .padding(.horizontal, 4)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var breakdownDisclosure: some View {
        VStack(spacing: 14) {
            Button {
                withAnimation(.smooth(duration: 0.3)) { showDetails.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(showDetails ? "Hide breakdown" : "Show breakdown")
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .rotationEffect(.degrees(showDetails ? 180 : 0))
                }
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
            }
            .buttonStyle(.glass)
            .sensoryFeedback(.impact(weight: .light), trigger: showDetails)

            if showDetails {
                VStack(spacing: 14) {
                    if let notes = result.notes {
                        VStack(alignment: .leading, spacing: 10) {
                            DetailRow(label: "Notes", value: notes, systemImage: "text.alignleft")
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(radius: PukkaTheme.Radius.large)
                        .foregroundStyle(.white)
                    }

                    if hasReadings {
                        SensorReadingsView(
                            weightGrams: result.weightGrams,
                            spectralBands: result.spectralBands,
                            materialSpectra: result.materialSpectra
                        )
                    }
                }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .move(edge: .top)),
                    removal: .opacity
                ))
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                onDismiss()
            } label: {
                Label("Done", systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .tint(.white)
            .foregroundStyle(.black)

            Button("Scan another") {
                onRescan()
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .sensoryFeedback(.impact(weight: .medium), trigger: 0)
        }
    }
}

// MARK: - Failure

struct FailureView: View {
    let error: PukkaError
    let onRetry: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                PulsingRing(color: .white.opacity(0.6), size: 220)
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 160, height: 160)
                    .glassEffect(
                        .regular.tint(.white.opacity(0.15)),
                        in: .circle
                    )
            }

            VStack(spacing: 8) {
                Text("Something went wrong")
                    .font(.pukkaDisplay(.title))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(error.errorDescription ?? "Please try again.")
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Spacer(minLength: 24)

            VStack(spacing: 10) {
                Button {
                    onRetry()
                } label: {
                    Label("Try again", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .tint(.white)
                .foregroundStyle(.black)

                Button("Close") { onDismiss() }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(error.errorDescription ?? "Scan failed")
    }
}
