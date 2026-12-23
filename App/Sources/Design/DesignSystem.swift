import AppKit
import SwiftUI

// Edgehop's look: a desk plan in chalk. Every colour, size and duration the interface uses lives here, by role.
// Views never use literals. See docs/design-system.md for the reasoning and the measured contrast table.

// MARK: - Colour

extension NSColor {
    /// A colour with a light ("slate in daylight") and a dark ("slate at night") value, plus stronger values
    /// for Increase Contrast.
    static func edgehop(light: UInt32, dark: UInt32, lightHC: UInt32? = nil, darkHC: UInt32? = nil, alpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let v: UInt32 = switch match {
            case .darkAqua?: dark
            case .accessibilityHighContrastDarkAqua?: darkHC ?? dark
            case .accessibilityHighContrastAqua?: lightHC ?? light
            default: light
            }
            return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
        }
    }
}

enum Palette {
    // Surfaces
    /// The window behind everything.
    static let window = Color(nsColor: .edgehop(light: 0xE3E8E3, dark: 0x1B272B))
    /// The desk plan itself: the slate.
    static let slate = Color(nsColor: .edgehop(light: 0xD6DED9, dark: 0x162024, lightHC: 0xCCD6D0, darkHC: 0x101719))
    /// Panels beside the plan (inspector, bottom bar, settings sections).
    static let panel = Color(nsColor: .edgehop(light: 0xEDF1EC, dark: 0x223136))
    /// Raised things on a panel: fields, the selected segment's well, cards in the guide.
    static let raised = Color(nsColor: .edgehop(light: 0xF6F8F4, dark: 0x2A3B40))

    // Ink (text and chalk lines)
    /// Primary text and chalk outlines.
    static let chalk = Color(nsColor: .edgehop(light: 0x18252A, dark: 0xEEF1EA, lightHC: 0x0B1316, darkHC: 0xFFFFFF))
    /// Secondary text.
    static let chalk2 = Color(nsColor: .edgehop(light: 0x3A4B50, dark: 0xBFCAC5, lightHC: 0x22312F, darkHC: 0xDCE4E0))
    /// Tertiary text: captions, units, hints.
    static let chalk3 = Color(nsColor: .edgehop(light: 0x4F6166, dark: 0x9FADA8, lightHC: 0x2F3E42, darkHC: 0xC6D1CC))
    /// Lines and control outlines that aren't text (3:1 against every surface).
    static let line = Color(nsColor: .edgehop(light: 0x6E7F7A, dark: 0x7E8F8A, lightHC: 0x46554F, darkHC: 0xA6B5B0))
    /// Hairlines that only separate (not relied on to see a control).
    static let hairline = Color(nsColor: .edgehop(light: 0x18252A, dark: 0xEEF1EA, alpha: 0.12))

    // Meaning
    /// Yellow chalk: doorways, the active screen, the primary action, selection.
    static let yellow = Color(nsColor: .edgehop(light: 0x6E5100, dark: 0xF1D27A, lightHC: 0x523C00, darkHC: 0xFFE08C))
    /// Fills in yellow chalk (primary buttons, the on switch): stronger in light mode so text on it reads.
    static let yellowFill = Color(nsColor: .edgehop(light: 0x8A6600, dark: 0xF1D27A, lightHC: 0x6A4E00, darkHC: 0xFFE08C))
    /// Text on a yellow fill.
    static let onYellow = Color(nsColor: .edgehop(light: 0xF6F8F4, dark: 0x162024))
    /// The active screen's chalk wash.
    static let activeWash = Color(nsColor: .edgehop(light: 0x8A6600, dark: 0xF1D27A, alpha: 0.16))
    /// A selected screen's wash.
    static let selectedWash = Color(nsColor: .edgehop(light: 0x18252A, dark: 0xEEF1EA, alpha: 0.07))
    /// Blue chalk: keyboard focus.
    static let focus = Color(nsColor: .edgehop(light: 0x1D5A80, dark: 0x9ACDE8, lightHC: 0x0F3F5E, darkHC: 0xBFE3F5))
    static let good = Color(nsColor: .edgehop(light: 0x2D6331, dark: 0xA9D9A1, lightHC: 0x1C4A20, darkHC: 0xC7F0C0))
    static let warning = Color(nsColor: .edgehop(light: 0x6E5100, dark: 0xF1D27A, lightHC: 0x523C00, darkHC: 0xFFE08C))
    static let bad = Color(nsColor: .edgehop(light: 0x9A3324, dark: 0xF2A595, lightHC: 0x7A2215, darkHC: 0xFFC2B5))
    /// The dimmed backdrop behind a sheet card.
    static let scrim = Color(nsColor: .edgehop(light: 0x18252A, dark: 0x000000, alpha: 0.35))
}

// MARK: - Type

/// Rubik (SIL Open Font License), bundled. Weights come from the variable font's named instances.
enum Typeface {
    static let family = "Rubik"

    enum Weight: String {
        case regular = "Rubik-Regular", medium = "Rubik-Medium", semibold = "Rubik-SemiBold", bold = "Rubik-Bold"
        var swiftUI: Font.Weight {
            switch self {
            case .regular: .regular
            case .medium: .medium
            case .semibold: .semibold
            case .bold: .bold
            }
        }
    }

    /// A Rubik font that follows the person's text size (Dynamic Type style scaling).
    static func font(_ size: CGFloat, _ weight: Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        Font.custom(family, size: size, relativeTo: style).weight(weight.swiftUI)
    }

    static func nsFont(_ size: CGFloat, _ weight: Weight = .regular) -> NSFont {
        let base = NSFont(name: family, size: size) ?? .systemFont(ofSize: size)
        let w: NSFont.Weight = switch weight {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
        let d = base.fontDescriptor.addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: w]])
        return NSFont(descriptor: d, size: size) ?? base
    }
}

/// The type scale. One title per surface, short body text.
enum TextRole {
    /// Window and sheet titles.
    static let title = Typeface.font(22, .semibold, relativeTo: .title2)
    /// Section headings.
    static let heading = Typeface.font(15, .semibold, relativeTo: .headline)
    /// Body text and control labels.
    static let body = Typeface.font(13, .regular, relativeTo: .body)
    static let bodyStrong = Typeface.font(13, .medium, relativeTo: .body)
    /// Captions, units, hints.
    static let caption = Typeface.font(11, .regular, relativeTo: .caption)
    static let captionStrong = Typeface.font(11, .medium, relativeTo: .caption)
    /// Screen names on the desk plan.
    static let screenName = Typeface.font(14, .medium, relativeTo: .headline)
    /// Numbers: sizes, addresses, ports.
    static let number = Typeface.font(12, .regular, relativeTo: .callout).monospacedDigit()
    /// Fingerprints, in tabular figures so the pairs line up.
    static let fingerprint = Typeface.font(13, .medium, relativeTo: .body).monospacedDigit()
}

// MARK: - Space, shape, motion

enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    /// The inspector's width.
    static let inspector: CGFloat = 288
    /// Height of a control row.
    static let control: CGFloat = 28
}

enum Radius {
    /// Controls: buttons, fields, segments.
    static let control: CGFloat = 7
    /// Panels and cards.
    static let panel: CGFloat = 12
    /// Screens on the plan are drawn square-cornered, as chalk rectangles.
    static let screen: CGFloat = 0
}

enum Stroke {
    /// A chalk outline on the plan.
    static let chalk: CGFloat = 2
    /// The selected screen's outline.
    static let selected: CGFloat = 3
    /// A doorway.
    static let doorway: CGFloat = 4
    static let doorwayDash: [CGFloat] = [10, 7]
    /// Control outlines and focus rings.
    static let control: CGFloat = 1.5
    static let focus: CGFloat = 2.5
}

enum Motion {
    /// Hovers and presses.
    static let quick = Animation.easeOut(duration: 0.12)
    /// A screen snapping into place, a panel appearing.
    static let settle = Animation.spring(duration: 0.28, bounce: 0.12)
    /// Reduce Motion: no movement, only a short fade.
    static let reduced = Animation.linear(duration: 0.1)

    static func choose(_ animation: Animation, reduceMotion: Bool) -> Animation { reduceMotion ? reduced : animation }
}

// MARK: - Fonts

enum FontLoader {
    /// Registers the bundled Rubik for this process. Info.plist's ATSApplicationFontsPath does the same at
    /// launch; this covers previews and tests.
    static func register() {
        guard let url = Bundle.main.url(forResource: "Rubik-Variable", withExtension: "ttf", subdirectory: "Fonts")
            ?? Bundle.main.url(forResource: "Rubik-Variable", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}
