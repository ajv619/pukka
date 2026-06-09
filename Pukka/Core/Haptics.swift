import UIKit
import CoreHaptics

// Haptics is a static facade over UIKit's feedback generators plus CoreHaptics
// for the richer patterns on result screens. The pattern here is that every
// state change in the scan flow fires a tightly-choreographed haptic paired
// with a synthesized tone from AudioFeedback — users literally feel and hear
// the state machine advance. Zero perceived lag because feedback generators
// are prepared eagerly.
enum Haptics {

    private static var engine: CHHapticEngine? = {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
        do {
            let engine = try CHHapticEngine()
            try engine.start()
            // If the engine stops (phone call, app backgrounded), restart it automatically
            engine.resetHandler = { try? engine.start() }
            engine.stoppedHandler = { _ in try? engine.start() }
            return engine
        } catch {
            return nil
        }
    }()

    // MARK: - Simple impacts

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
    }

    // MARK: - Custom patterns for scan results

    /// Ascending triple-tap — genuine verdict. Feels like a confirmation handshake.
    static func playGenuine() {
        notify(.success)
        playPattern(events: [
            .init(intensity: 0.6, sharpness: 0.4, time: 0.00),
            .init(intensity: 0.8, sharpness: 0.6, time: 0.15),
            .init(intensity: 1.0, sharpness: 0.9, time: 0.30)
        ])
    }

    /// Two solid thuds — counterfeit verdict. Deliberately not painful, but
    /// unambiguously "no". Descending sharpness so it reads as falling.
    static func playCounterfeit() {
        notify(.error)
        playPattern(events: [
            .init(intensity: 1.0, sharpness: 0.7, time: 0.00),
            .init(intensity: 1.0, sharpness: 0.3, time: 0.20)
        ])
    }

    /// Single sharp click — camera capture moment.
    static func playCapture() {
        playPattern(events: [
            .init(intensity: 0.9, sharpness: 1.0, time: 0.00)
        ])
    }

    private struct Event {
        let intensity: Float
        let sharpness: Float
        let time: TimeInterval
    }

    private static func playPattern(events: [Event]) {
        guard let engine else { return }
        let hapticEvents = events.map { event in
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: event.intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: event.sharpness)
                ],
                relativeTime: event.time
            )
        }
        do {
            let pattern = try CHHapticPattern(events: hapticEvents, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: 0)
        } catch {
            // Soft failure — haptics are decorative, never block user flow
        }
    }
}
