import Foundation

/// The colours an era's card is printed in.
///
/// Colours are stored as hex numbers so SwiftData can save them (views read
/// them as `Color`s, see `EraPalette+Color.swift`), and each era
/// can have its own palette taken from its photos (see `PaletteBuilder`).
/// The four designed palettes stay available as presets.
///
/// `nonisolated` lets SwiftData encode and decode this from any thread.
nonisolated struct EraPalette: Codable, Hashable, Sendable {
    /// The card's background.
    var paperHex: UInt32
    /// Text and icons on the card.
    var inkHex: UInt32
    /// The strips of tape holding photos down.
    var tapeHex: UInt32
    var tapeOpacity: Double

    // MARK: - Presets

    /// Card-white text, for dark paper: the icon's polaroid white.
    static let lightInkHex: UInt32 = 0xFBF7EE
    /// Vinyl-black text, for light paper: the icon's marker ink.
    static let darkInkHex: UInt32 = 0x1C1C1C

    /// Sunset-mustard tape, for dark paper.
    static let amberTape = (hex: UInt32(0xF2B545), opacity: 0.82)
    /// Card-white tape, for light paper.
    static let creamTape = (hex: UInt32(0xFBF7EE), opacity: 0.78)

    /// Inks and tapes from before the redesign, still saved on older eras,
    /// and what each now shows as.
    static let legacyHexes: [UInt32: UInt32] = [
        0x2E1C12: darkInkHex,
        0xFFF3E2: lightInkHex,
        0xFFF5DE: lightInkHex,
        0xFFEFE0: lightInkHex,
        0xF4CD82: amberTape.hex,
        0xFFF7EA: creamTape.hex,
    ]

    /// `hex`, or its current colour if it is a pre-redesign ink or tape.
    static func current(_ hex: UInt32) -> UInt32 { legacyHexes[hex] ?? hex }

    /// This palette as it shows today: any pre-redesign ink or tape swapped
    /// for the current one, and darker paper saved with dark ink (before
    /// darker shades took white text) finished again by today's rule.
    var current: EraPalette {
        let mapped = EraPalette(paperHex: paperHex, inkHex: Self.current(inkHex), tapeHex: Self.current(tapeHex), tapeOpacity: tapeOpacity)
        let paper = RGBColor(hex: paperHex).oklab
        guard mapped.inkHex == Self.darkInkHex,
              paper.lightness < EraBuildConfig.standard.lightInkBelowLightness
        else { return mapped }
        return PaletteBuilder.finish(paper: paper)
    }

    static let rust = EraPalette(paperHex: 0xA8492A, inkHex: lightInkHex, tapeHex: amberTape.hex, tapeOpacity: amberTape.opacity)
    static let olive = EraPalette(paperHex: 0x5A5B2E, inkHex: lightInkHex, tapeHex: amberTape.hex, tapeOpacity: amberTape.opacity)
    static let marigold = EraPalette(paperHex: 0xE9B44C, inkHex: darkInkHex, tapeHex: creamTape.hex, tapeOpacity: creamTape.opacity)
    static let oxblood = EraPalette(paperHex: 0x5B2E2A, inkHex: lightInkHex, tapeHex: amberTape.hex, tapeOpacity: amberTape.opacity)

    /// The designed palettes, used when an era's photos don't give a usable colour.
    static let presets: [EraPalette] = [.rust, .olive, .marigold, .oxblood]
}
