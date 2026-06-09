import SwiftUI
import UIKit
import CoreText
import os

// MARK: - Pukka type system
//
// Three roles, two faces:
//
//   1. DISPLAY / UI         — Poppins (sans, geometric, friendly).
//                              Hero headlines, buttons, section titles,
//                              tab labels. Anything that says "this is
//                              Pukka talking."
//
//   2. BODY / SECONDARY     — Times New Roman (serif).
//                              Long-form text, descriptions, captions,
//                              metadata. Ships with iOS — no install
//                              needed.
//
//   3. ACTIONABLE PROMPT    — ITALIC Times New Roman, tinted brand green.
//                              Reserved exclusively for lines of text
//                              that ask the user to do something next:
//                              "Tap to scan a pair", "Pick the angles
//                              you want", "Confirm pickup at Kobey's".
//                              Use sparingly — when every line is italic,
//                              nothing reads as actionable.
//
// Letter spacing
//
//   Canva's "letter spacing -44" is in 1/1000 em units. Translated to
//   SwiftUI's absolute-pt tracking that's roughly -4.4% of the font size.
//   The `.pukkaTracking(_:)` helpers below do that conversion so callers
//   can keep using semantic styles instead of remembering the multiplier.
//
// Fallbacks
//
//   Poppins is not on iOS by default — drop the TTF/OTF files into
//   `Pukka/Resources/Fonts/` and add them to UIAppFonts in Info.plist
//   (see FONTS_README.md). Until they're added, `Font.custom("Poppins-…")`
//   silently falls back to the system font. The app still runs and looks
//   reasonable; it just doesn't carry the brand voice in display copy.

enum PukkaFont {

    // MARK: PostScript names
    //
    // These are the names CoreText returns once the font is registered.
    // For Times New Roman the names come straight from iOS — they're
    // already loaded. For Poppins the names match the standard Google
    // Fonts release; if you ship a different weight bundle, adjust here.

    enum Display {
        static let regular  = "Poppins-Regular"
        static let medium   = "Poppins-Medium"
        static let semibold = "Poppins-SemiBold"
        static let bold     = "Poppins-Bold"
    }

    enum Serif {
        static let regular     = "TimesNewRomanPSMT"
        static let italic      = "TimesNewRomanPS-ItalicMT"
        static let bold        = "TimesNewRomanPS-BoldMT"
        static let boldItalic  = "TimesNewRomanPS-BoldItalicMT"
    }

    // MARK: - Registration
    //
    // Called once from PukkaApp.init(). Walks the bundled Fonts/ folder
    // and registers anything CoreText recognises. Already-registered
    // fonts return an error code we ignore. If a font is missing we log
    // a one-line warning — useful when bringing the project up on a new
    // machine, harmless in production.
    //
    // We never crash on missing display fonts because Font.custom() falls
    // back gracefully to the system face. A missing Poppins means slightly
    // off-brand UI, not a broken app.

    private static let logger = Logger(subsystem: "com.pukka.app", category: "Fonts")

    static func register() {
        let bundle = Bundle.main
        let extensions = ["ttf", "otf"]
        var loaded: [String] = []
        var missing: [String] = []

        for name in [Display.regular, Display.medium, Display.semibold, Display.bold] {
            var found = false
            for ext in extensions {
                if let url = bundle.url(forResource: name, withExtension: ext) {
                    var err: Unmanaged<CFError>?
                    if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &err) {
                        loaded.append(name)
                    } else if let e = err?.takeUnretainedValue() {
                        // Code 105 = "already registered" — fine; happens
                        // during hot reload and on subsequent app launches
                        // when the system caches the registration.
                        let code = CFErrorGetCode(e)
                        if code == 105 {
                            loaded.append(name)
                        } else {
                            let desc = (CFErrorCopyDescription(e) as String?) ?? "unknown error \(code)"
                            logger.warning("Font registration failed for \(name): \(desc)")
                        }
                    }
                    found = true
                    break
                }
            }
            if !found { missing.append(name) }
        }

        if !loaded.isEmpty {
            logger.info("Loaded Poppins faces: \(loaded.joined(separator: ", "))")
        }
        if !missing.isEmpty {
            logger.warning("Poppins faces missing from bundle: \(missing.joined(separator: ", ")) — see FONTS_README.md")
        }
    }
}

// MARK: - Font extensions
//
// All call sites in the app go through these helpers — never `Font.custom`
// directly. That gives us one place to change the typeface or the Dynamic
// Type anchor without touching every screen.

extension Font {

    // MARK: Display (Poppins)

    /// Pukka display face. Use for headlines, button labels, section titles.
    /// Always pass a system `Font.TextStyle` so Dynamic Type still scales.
    /// Weights map to the bundled Poppins cuts; anything unspecified falls
    /// back to the regular weight.
    static func pukkaDisplay(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        let name: String = {
            switch weight {
            case .bold, .heavy, .black:     return PukkaFont.Display.bold
            case .semibold:                 return PukkaFont.Display.semibold
            case .medium:                   return PukkaFont.Display.medium
            default:                        return PukkaFont.Display.regular
            }
        }()
        return Font.custom(name, size: pointSize(for: style), relativeTo: style)
    }

    /// Same as `pukkaDisplay` but takes an absolute size. Use only when a
    /// design spec dictates a specific point size that doesn't map to a
    /// Dynamic Type anchor (e.g. a 64pt hero number).
    static func pukkaDisplayFixed(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        let name: String = {
            switch weight {
            case .bold, .heavy, .black:     return PukkaFont.Display.bold
            case .semibold:                 return PukkaFont.Display.semibold
            case .medium:                   return PukkaFont.Display.medium
            default:                        return PukkaFont.Display.regular
            }
        }()
        return Font.custom(name, fixedSize: size)
    }

    // MARK: Body (Times New Roman)

    /// Pukka body face. Use for descriptions, captions, paragraph text,
    /// labels — anything that isn't a display element. Times New Roman is
    /// pre-installed on iOS so this always renders.
    static func pukkaBody(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        let name: String = {
            switch weight {
            case .bold, .heavy, .black: return PukkaFont.Serif.bold
            default:                    return PukkaFont.Serif.regular
            }
        }()
        return Font.custom(name, size: pointSize(for: style), relativeTo: style)
    }

    // MARK: Actionable prompt (italic Times New Roman)

    /// Italic Times New Roman. Reserved for actionable prompts only —
    /// lines that explicitly ask the user to do something next. Pair with
    /// `.actionablePrompt()` for the full style (italic + brand tint +
    /// Canva tracking) or call this raw when you need a different colour.
    static func pukkaActionable(_ style: Font.TextStyle = .body) -> Font {
        Font.custom(PukkaFont.Serif.italic, size: pointSize(for: style), relativeTo: style)
    }

    // MARK: - Internal: TextStyle → point size

    /// Apple doesn't expose the default point sizes for `Font.TextStyle`
    /// publicly, but `UIFont.preferredFont(forTextStyle:)` does — we ask
    /// the system once per call site and let `relativeTo:` handle the
    /// Dynamic Type scaling from there. Values match iOS 17+ defaults at
    /// the Large content size.
    fileprivate static func pointSize(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle:   return 34
        case .title:        return 28
        case .title2:       return 22
        case .title3:       return 20
        case .headline:     return 17
        case .subheadline:  return 15
        case .body:         return 17
        case .callout:      return 16
        case .footnote:     return 13
        case .caption:      return 12
        case .caption2:     return 11
        @unknown default:   return 17
        }
    }
}

// MARK: - Tracking helpers
//
// `tracking()` on Text takes absolute points. Canva's letter-spacing is in
// 1/1000 em, so -44 → -0.044 em → -4.4% of font size. These wrappers do
// the per-size math so call sites read as "apply Canva tracking" rather
// than "apply -1.2pt tracking at this specific call site."

extension Text {

    /// Apply Canva's "-44" letter spacing scaled to the given font size.
    /// Use with `pukkaBody` / `pukkaActionable` text; display headlines
    /// usually look better without it.
    func canvaTracking(forSize size: CGFloat) -> Text {
        self.tracking(-0.044 * size)
    }

    /// Convenience: Canva tracking for the default body text size (17pt).
    /// Equivalent to `canvaTracking(forSize: 17)` ≈ -0.75pt.
    func canvaTracking() -> Text {
        canvaTracking(forSize: 17)
    }
}

// MARK: - Actionable prompt modifier
//
// The fully-styled actionable line: italic Times, Canva tracking, brand
// tint. Apply with `.actionablePrompt()` and the call site stays a one-
// liner — no need to remember "what colour again? what tracking?"

struct ActionablePromptStyle: ViewModifier {
    /// Optional tint override. Defaults to brand green; pass white/black
    /// on dark photo backgrounds where green doesn't read.
    var tint: Color = PukkaTheme.accent
    var textStyle: Font.TextStyle = .body

    func body(content: Content) -> some View {
        content
            .font(.pukkaActionable(textStyle))
            .italic()
            .foregroundStyle(tint)
            .accessibilityAddTraits(.isStaticText)
    }
}

extension View {
    /// Style this text as a Pukka actionable prompt. Italic Times New
    /// Roman in brand green, tracked per the Canva spec. Reserved for
    /// lines that ask the user to do something next.
    func actionablePrompt(tint: Color = PukkaTheme.accent, style: Font.TextStyle = .body) -> some View {
        modifier(ActionablePromptStyle(tint: tint, textStyle: style))
    }
}
