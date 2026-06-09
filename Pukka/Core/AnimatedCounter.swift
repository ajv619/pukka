import SwiftUI

// MARK: - AnimatedCounter
//
// Citi Bike-style odometer. Counts from 0 to `value` on appear, then holds.
// If `value` changes later (e.g. a new scan gets added while the user is
// on Profile) the counter animates from its current displayed number to
// the new one — not from 0 — so it reads as a live update rather than a
// re-reveal.
//
// Implementation note: we drive the tween with a `@State var displayed:
// Double` and let SwiftUI's `.animation(_:value:)` interpolate. Converting
// to Int in the label gives the odometer tick-through feel. Doing this
// with Double (instead of a `Timer` hand-rolling frame updates) means the
// animation cooperates with SwiftUI's transaction system — it pauses if
// the view disappears, respects Reduce Motion, and doesn't leak timers.

struct AnimatedCounter: View {
    /// The target number. When this changes, the counter tweens to the
    /// new value from its current displayed value.
    let value: Int

    /// How long the count-up takes. Default 0.8s feels snappy without
    /// being a blink — Citi Bike uses ~1s for its big stats.
    var duration: Double = 0.8

    /// SwiftUI font applied to the big number. Defaults to a large
    /// rounded display weight so the counter reads as a hero number.
    var font: Font = .system(size: 44, weight: .heavy, design: .rounded)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: Double = 0

    var body: some View {
        // Using `.contentTransition(.numericText)` on iOS 17+ gives the
        // digits a subtle slide-in when they change — costs nothing and
        // elevates the count-up feel past a plain label.
        Text(Int(displayed.rounded()).formatted(.number))
            .font(font)
            .contentTransition(.numericText(value: displayed))
            .monospacedDigit()
            .onAppear { start() }
            .onChange(of: value) { _, _ in start() }
            // The counter is already read aloud via the parent view's
            // accessibility label (see ProfileView). Marking this hidden
            // prevents VoiceOver from reading every intermediate tick.
            .accessibilityHidden(true)
    }

    private func start() {
        // Reduce Motion → jump straight to the final value. Otherwise
        // tween; SwiftUI's implicit animation handles interpolation.
        if reduceMotion {
            displayed = Double(value)
            return
        }
        // Reset to 0 only on first appear (displayed == 0 && value > 0).
        // On subsequent updates, tween from the current displayed value
        // so the number feels like it's ticking, not resetting.
        withAnimation(.easeOut(duration: duration)) {
            displayed = Double(value)
        }
    }
}

#Preview {
    VStack(spacing: 24) {
        AnimatedCounter(value: 12)
        AnimatedCounter(value: 247)
        AnimatedCounter(value: 3849)
    }
    .padding()
}
