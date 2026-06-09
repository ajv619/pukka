import SwiftUI
import UIKit

// MARK: - PukkaTheme
//
// The redesign trims the theme down to a small set of semantic tokens that
// play well with Liquid Glass. Everything that used to be a custom hex color
// or hand-rolled gradient is gone — the new design system tints glass with
// brand colors and lets the system handle elevation, separators, and depth.
//
// Brand:
//   - Pukka green is #24c16d. One value, both color schemes — we tested
//     dark mode at the same hue and the WCAG contrast still passes for
//     buttons and text on white/black backgrounds.
//
// Type:
//   - Display & UI       → Poppins (see Fonts.swift). Big headlines, button
//                          labels, hero copy, section titles.
//   - Body & secondary   → Times New Roman. Long-form text, descriptions,
//                          captions, metadata. Ships with iOS — zero install.
//   - Actionable prompt  → ITALIC Times New Roman, tinted with brand green.
//                          Reserved exclusively for actionable prompts: any
//                          line of text that asks the user to do something
//                          next ("Tap to scan", "Pick a photo", "Confirm
//                          purchase with shop"). Use sparingly — when every
//                          line is italic, nothing is.
//
//   The fixed Canva "letter spacing -44" maps to ~-4.4% of font size in
//   SwiftUI's tracking (which is absolute pt, not em). The helpers below do
//   the per-size math so callers don't have to think about it.

enum PukkaTheme {

    // MARK: - Brand

    /// Pukka green. Same value light + dark; the system handles contrast.
    static let accent = Color(hex: 0x24C16D)

    /// Slightly desaturated jade we use when we need the accent at lower
    /// emphasis (background tints, deep glass washes). Derived once here so
    /// every call site reads from a single source of truth.
    static let accentMuted = Color(hex: 0x24C16D, alpha: 0.18)

    // MARK: - Concentric corner radius

    /// Concentric shape rhythm per WWDC25. Outer containers use `large`,
    /// inner components use `medium`, chips use `small`. Anything tappable
    /// without a card around it uses `capsule` (∞).
    enum Radius {
        static let small: CGFloat = 12
        static let medium: CGFloat = 20
        static let large: CGFloat = 28
        static let hero: CGFloat = 36
    }
}

// MARK: - Verdict colors

extension Color {
    /// Verified-genuine — keyed to the brand accent. The strongest
    /// affirmative signal in the app.
    static let pukkaGenuine = PukkaTheme.accent

    /// Counterfeit. Soft red so the app reads as informative, not alarming.
    static let pukkaCounterfeit = Color(light: Color(hex: 0xE24E4E), dark: Color(hex: 0xFF6B6B))

    /// Inconclusive. Amber — neither pass nor fail; "look again."
    static let pukkaInconclusive = Color(light: Color(hex: 0xB8860B), dark: Color(hex: 0xE5B84C))
}

// Dot-shorthand support for places that take a `ShapeStyle` (foregroundStyle,
// fill, tint). Without this, writing `.pukkaCounterfeit` inside e.g.
// `.foregroundStyle(.pukkaCounterfeit)` fails — Swift would look for the
// property on `ShapeStyle`, not on `Color`. Apple uses the same constraint
// (`Self == Color`) for system shorthands like `.red`, `.blue`, etc.
extension ShapeStyle where Self == Color {
    static var pukkaGenuine: Color      { .pukkaGenuine }
    static var pukkaCounterfeit: Color  { .pukkaCounterfeit }
    static var pukkaInconclusive: Color { .pukkaInconclusive }
}

// MARK: - Verdict color helper

extension Verdict {
    /// The semantic color associated with this verdict. Centralized here so
    /// every screen that renders a verdict (rows, badges, hero icons) reads
    /// from the same source of truth.
    var color: Color {
        switch self {
        case .genuine:      return .pukkaGenuine
        case .counterfeit:  return .pukkaCounterfeit
        case .inconclusive: return .pukkaInconclusive
        }
    }

    /// SF Symbol used everywhere this verdict is rendered. Seal family keeps
    /// the silhouette constant; only the inner glyph changes.
    var symbolName: String {
        switch self {
        case .genuine:      return "checkmark.seal.fill"
        case .counterfeit:  return "xmark.seal.fill"
        case .inconclusive: return "questionmark.seal.fill"
        }
    }

    /// Hero copy for the result screen. "Authentic" reads warmer than the
    /// raw enum displayName ("Genuine") on a celebratory full-screen reveal.
    var heroHeadline: String {
        switch self {
        case .genuine:      return "Authentic"
        case .counterfeit:  return "Counterfeit"
        case .inconclusive: return "Needs another look"
        }
    }
}

// MARK: - Color utilities

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    /// Light/dark companion initializer. The system can't always do this with
    /// a single `Color` literal because we want different hex values per
    /// appearance — going through UIColor's `init(dynamicProvider:)` is the
    /// only path that survives a trait collection change at runtime.
    init(light: Color, dark: Color) {
        self = Color(UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(dark)
                : UIColor(light)
        })
    }
}
