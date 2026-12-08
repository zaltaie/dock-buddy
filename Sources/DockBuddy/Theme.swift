import AppKit
import SwiftUI

// The welcome's colours, type and motion, in one place. Each colour has a light and a dark
// value, and stronger ones for Increase Contrast. Contrast measured 2026-12-07:
// ink2 #5C5C61 on the page #F5F5F7 is 6.1:1 and on white 6.7:1 (macOS's own secondary grey
// is 4.0:1 on white, short of 4.5:1 for small text); #A1A1A6 on #1C1C1E is 6.6:1.
// ink3, for marks that aren't words (an empty radio, an idle page dot), is 3:1 or more.

extension Color {
    /// The welcome's page: a soft grey in light mode, so white things (Buddy, its bubble, the
    /// cards) stand out from it instead of melting into it.
    static let welcomePage = adaptive(light: 0xF5F5F7, dark: 0x1C1C1E)
    /// A card or bubble on that page.
    static let welcomeCard = adaptive(light: 0xFFFFFF, dark: 0x2C2C2E)
    /// The hairline round a card, firmer with Increase Contrast.
    static let welcomeEdge = Color(nsColor: NSColor(name: nil) { appearance in
        switch appearance.contrastMatch {
        case .accessibilityHighContrastDarkAqua: NSColor.white.withAlphaComponent(0.4)
        case .accessibilityHighContrastAqua: NSColor.black.withAlphaComponent(0.35)
        case .darkAqua: NSColor.white.withAlphaComponent(0.1)
        default: NSColor.black.withAlphaComponent(0.08)
        }
    })
    /// Words under a title: subtitles, details, counts' units.
    static let ink2 = adaptive(light: 0x5C5C61, dark: 0xA1A1A6, lightHigh: 0x3A3A3C, darkHigh: 0xD1D1D6)
    /// Marks that aren't words: an empty radio, an idle page dot.
    static let ink3 = adaptive(light: 0x808085, dark: 0x7C7C81, lightHigh: 0x5C5C61, darkHigh: 0xAEAEB2)
    /// The small Docks on the ways to tidy: the surface behind the Dock preview, a step deeper.
    static let miniDock = adaptive(light: 0xECECEF, dark: 0x1C1C1E)

    /// One colour for light and dark, and for each with Increase Contrast.
    static func adaptive(light: UInt32, dark: UInt32, lightHigh: UInt32? = nil, darkHigh: UInt32? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            switch appearance.contrastMatch {
            case .accessibilityHighContrastDarkAqua: NSColor(hex: darkHigh ?? dark)
            case .accessibilityHighContrastAqua: NSColor(hex: lightHigh ?? light)
            case .darkAqua: NSColor(hex: dark)
            default: NSColor(hex: light)
            }
        })
    }
}

private extension NSAppearance {
    var contrastMatch: NSAppearance.Name? {
        bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// The welcome's type. The Mac has no Dynamic Type, so these are sizes; they're larger than
/// the system's text styles because the window is large and the welcome is read once.
extension Font {
    static let welcomeTitle = Font.system(size: 32, weight: .bold)
    static let welcomeSubtitle = Font.system(size: 17)
    static let welcomeBubble = Font.system(size: 15, weight: .semibold)
    static let welcomeRowTitle = Font.system(size: 15, weight: .semibold)
    static let welcomeRowDetail = Font.system(size: 13)
    static let welcomeCount = Font.system(size: 28, weight: .heavy)
    static let welcomeRadio = Font.system(size: 22)
    static let welcomeIcon = Font.system(size: 18, weight: .semibold)
}

/// How the welcome moves: quick and eased out, nothing over half a second, and a plain fade
/// under Reduce Motion.
enum Motion {
    /// A page sliding in, Buddy resizing, the Dock rising.
    static func page(_ reduce: Bool) -> Animation { reduce ? .easeOut(duration: 0.2) : .snappy(duration: 0.4) }
    /// Your Dock folding into folders, or opening back out.
    static func dock(_ reduce: Bool) -> Animation { reduce ? .easeOut(duration: 0.2) : .snappy(duration: 0.45) }
    /// Choosing something: a ring, a tick, a count.
    static let choose = Animation.snappy(duration: 0.25)
    /// The pointer over something.
    static let hover = Animation.snappy(duration: 0.15)
    /// Something arriving on a page.
    static let arrive = Animation.snappy(duration: 0.35)
    /// Buddy's bubble popping open.
    static let pop = Animation.spring(duration: 0.35, bounce: 0.35)
    /// Items on a page arrive one after another, a beat apart.
    static func stagger(_ order: Int) -> Duration { .milliseconds(140 + 70 * order) }
    /// A press going down and coming back: quicker than anything else, so a click feels instant.
    static let press = Animation.snappy(duration: 0.12)
}

/// Cards, tiles and cells you click: while the button is held they sink a little and darken,
/// as an icon in the Dock does, so every click has the same feel. Hover stays each view's own.
/// Under Reduce Motion they only darken.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressStyle {
    /// See `PressStyle`.
    static var press: PressStyle { PressStyle() }
}
