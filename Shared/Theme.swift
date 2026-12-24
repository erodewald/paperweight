import SwiftUI

// MARK: - Quiet Glass color tokens

extension Color {
    init(pwHex hex: UInt, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// "Quiet Glass" — OLED-black, one warm-green accent, clay for the exit.
enum PW {
    static let black         = Color(pwHex: 0x000000)
    static let surface       = Color(pwHex: 0x0B0F0B)
    static let surfaceRaised  = Color(pwHex: 0x0C100C)
    static let deepForest    = Color(pwHex: 0x16251A)
    static let moss          = Color(pwHex: 0x5E8C4F)
    static let mossLight     = Color(pwHex: 0x6F9C5E)
    static let sage          = Color(pwHex: 0x9DC47B)   // primary action / accent
    static let dawnGlow      = Color(pwHex: 0xBCE890)   // brightest accent
    static let clay          = Color(pwHex: 0xC8A27B)   // escape-hatch / destructive
    static let textPrimary   = Color(pwHex: 0xECF1E6)
    static let textMuted     = Color(pwHex: 0xA3AF9B)   // v2 secondary text
    static let textLabel     = Color(pwHex: 0x7D8A75)   // v2 section labels, footnotes and captions
    static let textFaint     = Color(pwHex: 0x5A6356)   // glyphs, axis marks, disabled — under the 4.6:1 text floor
    static let textFaintest  = Color(pwHex: 0x4A5247)
    static let warn          = Color(pwHex: 0xB07C7C)   // the one red-ish warning line
    // Locked-screen forest palette. Depth is read entirely through value here —
    // the far trees are nearly the background, the near ones nearly the moss.
    static let treeDark      = Color(pwHex: 0x101C12)   // furthest pines
    static let treeMid       = Color(pwHex: 0x1D3322)   // mid-ground canopy
    static let treeFront     = Color(pwHex: 0x2E4A30)   // nearest canopy
    static let trunk         = Color(pwHex: 0x1A2C1C)
    static let bush          = Color(pwHex: 0x234026)
    static let stem          = Color(pwHex: 0x3D5C36)
    static let groundBack    = Color(pwHex: 0x0E1810)
    static let groundFront   = Color(pwHex: 0x0B140C)
    static let onAccent      = Color(pwHex: 0x0A140B)   // text/icon on a sage button
    static let encourage     = Color(pwHex: 0xA9B5A1)   // poetic lines

    static let hairline      = Color.white.opacity(0.07)
    static let separator     = Color.white.opacity(0.06)
}

// MARK: - Typography (Spectral + Schibsted Grotesk)

extension Font {
    /// Spectral Light — display headings and every poetic/encouragement line.
    static func spectral(_ size: CGFloat, italic: Bool = false) -> Font {
        .custom(italic ? "Spectral-LightItalic" : "Spectral-Light", size: size)
    }

    /// Schibsted Grotesk (variable) — all interface text. Weight interpolates.
    static func grotesk(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("SchibstedGrotesk-Regular", size: size).weight(weight)
    }
}

// MARK: - Shared view helpers

extension View {
    /// Uppercase section label in the faint tracked style above grouped cards.
    func pwSectionLabel() -> some View {
        self.font(.grotesk(11, weight: .semibold))
            .tracking(1.8)
            .foregroundStyle(PW.textFaint)
            .textCase(.uppercase)
    }

    /// Uppercase section label for **app screens**, at the v2 13px text floor.
    /// Widgets keep `pwSectionLabel()` — they have their own space budget, and
    /// raising the floor there overflows the small widget.
    func pwScreenLabel() -> some View {
        self.font(.grotesk(13, weight: .semibold))
            .tracking(2.4)
            .foregroundStyle(PW.textLabel)
            .textCase(.uppercase)
    }
}
