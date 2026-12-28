import CoreText
import SwiftUI

/// Caffy's shared colours, type and shapes, taken from the app icon: a
/// polaroid sunset tucked into a teal record sleeve, drawn in thick marker
/// lines on warm paper. Values come from the Caffy design system.
enum Theme {
    // MARK: Colour

    /// Paper and ink. These stay the same in light and dark mode, because the
    /// app is printed on paper. Only onboarding has a night look (`Night`).
    /// Screen background: the paper behind the icon's art.
    static let paper = Color(hex: 0xEFE4CF)
    /// Cards, sheets and polaroid frames that sit on paper.
    static let card = Color(hex: 0xFBF7EE)
    /// Main text and headings: the icon's marker outlines.
    static let ink = Color(hex: 0x1C1C1C)
    /// Secondary text: captions, metadata, helper lines.
    static let inkSoft = Color(hex: 0x5C564C)
    /// The thick hand-drawn outline around cards, buttons and stickers.
    static let line = Color(hex: 0x1C1C1C)
    /// Quiet dividers between list rows. Decorative only, never text.
    static let hairline = Color(hex: 0xD9CDB6)

    /// Primary: the record label and sun. The one thing to tap on a screen.
    static let recordRed = Color(hex: 0xE5533D)
    /// Text and icons on `recordRed` and `Night.recordRed` fills: white.
    /// 3.7:1 on record red (3.1:1 at night), which passes for the bold
    /// labels it's used for (see `DesignContrastTests`).
    static let onRecordRed = Color(hex: 0xFFFFFF)
    /// Text and icons on `sleeveTeal` and `sunsetMustard` fills.
    static let onAccent = Color(hex: 0x1C1C1C)
    /// Red used as text: links, era dates, error lines.
    static let redText = Color(hex: 0xB3381F)
    /// Secondary: the record sleeve. Secondary buttons, selection, progress.
    static let sleeveTeal = Color(hex: 0x7FB7A4)
    /// Teal used as text, such as a success line.
    static let tealText = Color(hex: 0x2F6B5B)
    /// Accent: the polaroid sunset. Badges, now-playing, tape. Sparingly.
    static let sunsetMustard = Color(hex: 0xF2B545)

    /// The onboarding night look, on the icon's vinyl black.
    enum Night {
        static let paper = Color(hex: 0x1C1C1C)
        static let card = Color(hex: 0x282522)
        static let ink = Color(hex: 0xEFE4CF)
        static let inkSoft = Color(hex: 0xA79F91)
        static let line = Color(hex: 0xEFE4CF)
        static let recordRed = Color(hex: 0xF06A52)
        static let redText = Color(hex: 0xF06A52)
        static let tealText = Color(hex: 0x8CC4B1)
        /// The sticker shadow on vinyl black.
        static let shadow = Color(hex: 0x000000)
    }

    /// The song lists on era cards, and the playlists on the profile, are
    /// drawn as a piece of Apple Music: its
    /// font (SF Pro) and its colours, which follow the phone's light and dark
    /// mode. This is the one deliberate exception to Shantell Sans and to the
    /// paper palette, so the list reads as Apple Music placed in the app.
    enum AppleMusic {
        static let background = Color(uiColor: .systemBackground)
        static let title = Color(uiColor: .label)
        static let subtitle = Color(uiColor: .secondaryLabel)
        static let accessory = Color(uiColor: .tertiaryLabel)
        static let separator = Color(uiColor: .separator)

        static let titleFont = Font.body
        static let subtitleFont = Font.subheadline
        static let headerFont = Font.subheadline.weight(.semibold)

        /// Cover art in a song row, and its corners.
        static let artworkSide: CGFloat = 48
        static let artworkCorner: CGFloat = 5
        static let rowMinHeight: CGFloat = 64
        static let artworkSpacing: CGFloat = 12
    }

    // MARK: Shape

    /// Outline widths, in the `line` colour.
    enum Stroke {
        /// Cards, buttons and stickers.
        static let bold: CGFloat = 3
        /// Small things: chips, swatches, icons.
        static let thin: CGFloat = 2
    }

    enum Radius {
        /// Chips, small thumbnails, photo corners.
        static let sm: CGFloat = 8
        /// Swatches, list cells, text fields.
        static let md: CGFloat = 14
        /// Cards and sheets.
        static let lg: CGFloat = 22
        /// Era photos and the prints that hold them: square, like real prints.
        static let photo: CGFloat = 0
    }

    enum Space {
        static let s1: CGFloat = 4
        static let s2: CGFloat = 8
        static let s3: CGFloat = 12
        static let s4: CGFloat = 16
        static let s6: CGFloat = 24
        static let s8: CGFloat = 32
    }

    /// The hard, unblurred offset under stickers.
    static let stickerOffset: CGFloat = 3
    /// The sticker shadow colour.
    static let stickerShadow = Color(hex: 0x1C1C1C)

    // MARK: Type

    /// Fascinate: the wordmark, screen titles and era names. One weight only,
    /// so hierarchy comes from size. Short phrases at 24pt or more only.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("Fascinate-Regular", size: size, relativeTo: style)
    }

    /// Shantell Sans weights.
    enum Weight: String {
        case regular = "ShantellSans-Regular"
        case medium = "ShantellSans-Medium"
        case semibold = "ShantellSans-SemiBold"
        case bold = "ShantellSans-Bold"
    }

    /// Shantell Sans: everything you read or tap. `relativeTo` scales it
    /// with Dynamic Type.
    static func text(_ size: CGFloat, weight: Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    /// The handwritten-feeling date on each era: Shantell Sans Medium Italic.
    static func eraDate(_ size: CGFloat = 22) -> Font {
        .custom("ShantellSansItalic-MediumItalic", size: size, relativeTo: .title2)
    }

    // The type scale.
    /// "Caffy" on onboarding.
    static let wordmark = display(64, relativeTo: .largeTitle)
    /// Big screen titles.
    static let displayXL = display(displayXLSize, relativeTo: .largeTitle)
    static let displayXLSize: CGFloat = 40
    /// Era names, section titles.
    static let displayLG = display(30, relativeTo: .title)
    /// Short card titles; the smallest Fascinate size.
    static let displayMD = display(24, relativeTo: .title2)
    /// Sentence headings, sheet titles.
    static let headline = text(20, weight: .bold, relativeTo: .title3)
    /// Reading text.
    static let body = text(17)
    /// Row titles, emphasis.
    static let bodyStrong = text(17, weight: .semibold)
    /// Button labels.
    static let button = text(17, weight: .bold)
    /// Secondary lines.
    static let callout = text(15, relativeTo: .callout)
    /// Tags and counts. Pair with `labelTracking`.
    static let label = text(13, weight: .semibold, relativeTo: .footnote)
    /// Timestamps, fine print.
    static let caption = text(12, weight: .medium, relativeTo: .caption)
    /// 0.02em at 13pt.
    static let labelTracking: CGFloat = 0.26

    /// Loads the fonts in `Resources/Fonts`. Registering them here means the
    /// generated Info.plist doesn't need a list of font files.
    static func registerFonts() {
        let names = [
            "Fascinate-Regular", "ShantellSans-Regular", "ShantellSans-Medium",
            "ShantellSans-SemiBold", "ShantellSans-Bold", "ShantellSans-MediumItalic",
        ]
        for name in names {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else {
                assertionFailure("Missing font: \(name)")
                continue
            }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

extension Color {
    /// A colour from a hex number, such as `0xEFE4CF`.
    nonisolated init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
