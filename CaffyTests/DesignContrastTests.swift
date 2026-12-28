import SwiftUI
import Testing
import UIKit
@testable import Caffy

/// The redesign's colour pairings stay readable: WCAG AA, 4.5:1, for text.
@MainActor
struct DesignContrastTests {
    private static func rgb(_ color: Color) -> RGBColor {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return RGBColor(red: red, green: green, blue: blue)
    }

    private static func contrast(_ a: Color, _ b: Color) -> Double {
        rgb(a).contrastRatio(with: rgb(b))
    }

    @Test func genreNamesReadOnTheirBands() {
        for (index, tone) in (GenreRiver.palette + [GenreRiver.otherTone]).enumerated() {
            #expect(Self.contrast(tone.fill, tone.ink) >= 4.5, "genre tone \(index)")
        }
    }

    @Test func textPairingsPassAA() {
        let pairs: [(String, Color, Color)] = [
            ("ink on paper", Theme.ink, Theme.paper),
            ("ink on card", Theme.ink, Theme.card),
            ("inkSoft on paper", Theme.inkSoft, Theme.paper),
            ("inkSoft on card", Theme.inkSoft, Theme.card),
            ("redText on paper", Theme.redText, Theme.paper),
            ("redText on card", Theme.redText, Theme.card),
            ("tealText on paper", Theme.tealText, Theme.paper),
            // The listen button over its progress (loading, "Playlist
            // ready"): ink on the mustard and on the red not yet reached.
            ("ink on record red", Theme.onAccent, Theme.recordRed),
            ("ink on sleeve teal", Theme.onAccent, Theme.sleeveTeal),
            ("ink on mustard", Theme.onAccent, Theme.sunsetMustard),
            // The Notifications step's title, on the Photos step's sky.
            ("title on the day sky", OnboardingStyle.palette(for: .light).title, SceneColors.colors(for: .light).sunsetSky),
            ("title on the night sky", OnboardingStyle.palette(for: .dark).title, SceneColors.colors(for: .dark).sunsetSky),
            ("night ink on night paper", Theme.Night.ink, Theme.Night.paper),
            ("night inkSoft on night paper", Theme.Night.inkSoft, Theme.Night.paper),
            ("night ink on night card", Theme.Night.ink, Theme.Night.card),
            ("night teal text", Theme.Night.tealText, Theme.Night.paper),
        ]
        for (name, text, ground) in pairs {
            #expect(Self.contrast(text, ground) >= 4.5, "\(name)")
        }
    }

    /// White on record red is 3.7:1 (3.1:1 on the night red): kept, because
    /// the red is the icon's own, and text on it is bold button labels, so
    /// it's held to WCAG AA for large text, 3:1. Nothing else may use it.
    @Test func whiteOnRecordRedPassesLargeTextAA() {
        let pairs: [(String, Color, Color)] = [
            ("white on record red", Theme.onRecordRed, Theme.recordRed),
            ("white on night record red", Theme.onRecordRed, Theme.Night.recordRed),
        ]
        for (name, text, ground) in pairs {
            #expect(Self.contrast(text, ground) >= 3, "\(name)")
        }
    }

    /// A mid blue like a dusk sky: darker shades take white text, and the
    /// paper deepens just enough for it to pass AA.
    @Test func darkerShadesTakeWhiteText() {
        let blue = RGBColor(hex: 0x458AD3)
        let palette = PaletteBuilder.finish(paper: blue.oklab)
        #expect(palette.inkHex == EraPalette.lightInkHex)
        #expect(palette.tapeHex == EraPalette.amberTape.hex)
        #expect(RGBColor(hex: palette.paperHex).contrastRatio(with: RGBColor(hex: palette.inkHex)) >= 4.5)

        // An era saved before this rule, with black text, shows the same.
        let saved = EraPalette(paperHex: 0x458AD3, inkHex: EraPalette.darkInkHex, tapeHex: EraPalette.creamTape.hex, tapeOpacity: 0.78)
        #expect(saved.current == palette)
        // Light paper keeps its dark ink.
        #expect(EraPalette.marigold.current == .marigold)
    }

    /// Night text still reads on the lightest mottling of the black card
    /// stock (`PaperGrainDark` lightens vinyl black by up to 9% white).
    @Test func nightTextReadsOnTheCardStock() {
        let black = Self.rgb(Theme.Night.paper)
        let lightest = RGBColor(
            red: black.red + (1 - black.red) * 0.09,
            green: black.green + (1 - black.green) * 0.09,
            blue: black.blue + (1 - black.blue) * 0.09
        )
        #expect(Self.rgb(Theme.Night.ink).contrastRatio(with: lightest) >= 4.5)
        #expect(Self.rgb(Theme.Night.inkSoft).contrastRatio(with: lightest) >= 4.5)
    }

    @Test func oldErasShowTheNewInks() {
        let old = EraPalette(paperHex: 0xE9B44C, inkHex: 0x2E1C12, tapeHex: 0xFFF7EA, tapeOpacity: 0.78)
        #expect(EraPalette.current(old.inkHex) == EraPalette.darkInkHex)
        #expect(EraPalette.current(old.tapeHex) == EraPalette.creamTape.hex)
        #expect(EraPalette.current(0xA8492A) == 0xA8492A)
    }
}
