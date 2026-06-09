import SwiftUI

// MARK: - MascotPlaceholder
//
// ────────────────────────────────────────────────────────────────────────────
// TODO (illustrator): Replace the SF Symbol below with real mascot artwork.
// Empty states currently use stock SF Symbols because generic icons feel
// impersonal — a custom mascot with personality is the single biggest lever
// for making empty moments feel like "Pukka" instead of "another app."
//
// Slots needed (deliver as PDF vectors or 1x/2x/3x PNGs, sized ~160pt square):
//
//   1. `mascot-empty-home`     — HomeView "No scans yet" strip
//                                mood: friendly / inviting, "let's start"
//   2. `mascot-empty-history`  — LogView full-screen empty state
//                                mood: patient / waiting, "nothing here yet"
//   3. `mascot-failed-scan`    — ScanFlowView FailureView hero
//                                mood: sheepish / apologetic, "we whiffed it"
//
// Drop the asset name into `imageName` on each call site below. The placeholder
// view preserves layout dimensions exactly so the swap is a one-line change.
// ────────────────────────────────────────────────────────────────────────────
//
// Until the illustrator delivers, this view renders a framed SF Symbol over
// a soft gradient puck so the empty states don't look broken. The dashed
// border is a visual cue to anyone scanning the app that "this slot is a
// placeholder, not a final design."

struct MascotPlaceholder: View {
    /// Which empty-state slot this instance represents. Used to pick an
    /// appropriate placeholder SF Symbol and to annotate the asset slug.
    enum Slot {
        case home      // "No scans yet" on the Home tab
        case history   // "No scans yet" on the History tab
        case failure   // Scan flow failure

        var systemImage: String {
            switch self {
            case .home:    return "shoeprints.fill"
            case .history: return "tray"
            case .failure: return "wifi.exclamationmark"
            }
        }

        /// The asset name the illustrator should ship. Kept in one place so
        /// the swap (placeholder → real art) is trivial.
        var assetName: String {
            switch self {
            case .home:    return "mascot-empty-home"
            case .history: return "mascot-empty-history"
            case .failure: return "mascot-failed-scan"
            }
        }
    }

    let slot: Slot
    var size: CGFloat = 160

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            // Soft gradient puck — gives the placeholder visual presence
            // without pretending to be a real illustration.
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            PukkaTheme.accent.opacity(0.18),
                            PukkaTheme.accent.opacity(0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // Dashed border flags this as a placeholder, not finished art.
            // Once the mascot ships, delete the ZStack and render the Image
            // directly — see the TODO at the top of this file.
            Circle()
                .strokeBorder(
                    PukkaTheme.accent.opacity(0.4),
                    style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])
                )

            Image(systemName: slot.systemImage)
                .font(.system(size: size * 0.36, weight: .regular))
                .foregroundStyle(PukkaTheme.accent.opacity(0.75))
                .symbolRenderingMode(.hierarchical)
        }
        .frame(width: size, height: size)
        .scaleEffect(appeared ? 1.0 : 0.85)
        .opacity(appeared ? 1.0 : 0.0)
        .onAppear {
            withAnimation(
                reduceMotion
                    ? .linear(duration: 0.25)
                    : .spring(response: 0.5, dampingFraction: 0.75)
            ) {
                appeared = true
            }
        }
        // Flagged as placeholder in the accessibility tree so screen-reader
        // users aren't misled by a decorative illustration.
        .accessibilityHidden(true)
    }
}

#Preview("All slots") {
    VStack(spacing: 24) {
        MascotPlaceholder(slot: .home)
        MascotPlaceholder(slot: .history)
        MascotPlaceholder(slot: .failure)
    }
    .padding()
}
