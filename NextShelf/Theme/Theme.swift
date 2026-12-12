import SwiftUI

/// NextShelf design tokens — the web's design system (Dec 2026, "NextShelf Design System"),
/// Apple-native: system greys, SF type, Apple's green/red/blue/amber.
///
/// Colours live in the asset catalog (Assets.xcassets) with light/dark
/// variants, so the app follows the system appearance:
///
///   paper  #F2F2F7 (light) / #000000 (dark)
///   card   #FFFFFF        / #1C1C1E
///   ink    #111114        / #F2F2F7
///   muted  #6E6E73        / #8E8E93
///   line   #E5E5EA        / #38383A
///   blue   #007AFF        / #0A84FF
///   green  #34C759        / #30D158 — direction ONLY, never status
///   red    #FF3B30        / #FF453A — direction ONLY, never status
///   amber  #C27C00        / #FFD60A — warnings, the trigger
///
/// Lineage: the *approach* (one named-colour struct the whole app reads
/// from) is the Regulur `ColorsConfig` pattern. The colours are NextShelf's.
enum NSColor {
    static let paper = Color("Paper")
    static let card = Color("Card")
    static let ink = Color("Ink")
    static let muted = Color("Muted")
    static let line = Color("Line")
    static let blue = Color("BrandBlue")
    /// Green is reserved for direction (up / positive %) only.
    static let up = Color("UpGreen")
    /// Red is reserved for direction (down / negative %) only.
    static let down = Color("DownRed")
    static let amber = Color("Amber")
}

enum NSFont {
    /// Big headings. The design system uses Inter on the web; SF Pro is its native match on iOS.
    static let serif = Font.system(.largeTitle, design: .default).weight(.bold)
    static func serif(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
    /// Prices and levels: tabular figures so columns line up (JetBrains Mono on the web).
    static func number(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .default).monospacedDigit()
    }
}

enum NSLayout {
    static let cornerRadius: CGFloat = 16
    static let smallRadius: CGFloat = 12
    static let screenPadding: CGFloat = 16
}
