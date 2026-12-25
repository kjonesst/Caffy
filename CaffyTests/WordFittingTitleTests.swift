import SwiftUI
import Testing
@testable import Caffy

/// Only a title with a word too wide for its line is drawn smaller.
@MainActor
struct WordFittingTitleTests {
    /// About the room a title has on Home on the narrowest current iPhone.
    private nonisolated static let width: CGFloat = 330

    private func size(_ title: String, _ typeSize: DynamicTypeSize = .large, width: CGFloat = Self.width) -> CGFloat? {
        WordFittingTitle.fittingSize(for: title, width: width, typeSize: typeSize)
    }

    /// How wide SwiftUI really draws `word` on one line, in the title's font.
    private func drawnWidth(_ word: String, in title: String, width: CGFloat, typeSize: DynamicTypeSize) -> CGFloat {
        let text = Text(word)
            .font(WordFittingTitle.font(for: title, width: width, typeSize: typeSize))
            .fixedSize()
            .dynamicTypeSize(typeSize)
        return UIHostingController(rootView: text).sizeThatFits(in: CGSize(width: 5_000, height: 5_000)).width
    }

    @Test(arguments: ["Hobart", "Spring into summer in Wollongong", "November to December in Canberra", "Autumn in Woolloomooloo", "Stratford-upon-Avon", ""])
    func ordinaryTitlesKeepTheirSize(title: String) {
        #expect(size(title) == nil)
    }

    /// Measured as SwiftUI lays it out, on narrow and wide cards.
    @Test(arguments: ["Northumberland", "Friedrichshafen", "Kirkcudbrightshire", "Llanfairpwllgwyngyll", "Woolloomooloo"])
    func aLongWordIsDrawnOnOneLine(word: String) {
        for typeSize in [DynamicTypeSize.small, .large, .xxxLarge] {
            for width in stride(from: CGFloat(300), through: 410, by: 5) {
                let drawn = drawnWidth(word, in: "Spring in \(word)", width: width, typeSize: typeSize)
                #expect(drawn > 0 && drawn <= width, "\(word) at \(typeSize) in \(width)")
            }
        }
    }

    @Test func itsOnlyAsSmallAsItNeedsToBe() throws {
        let size = try #require(size("Spring in Northumberland"))
        #expect(size > 34 && size < Theme.displayXLSize)
        #expect(self.size("Spring in Northumberland", width: 500) == nil)
    }

    @Test func aBiggerTextSizeCountsAndTitlesNeverGetTiny() throws {
        #expect(size("Spring in Wollongong") == nil)
        #expect(size("Spring in Wollongong", .accessibility5) != nil)
        #expect(size("Llanfairpwllgwyngyll", width: 20) == Theme.displayXLSize * WordFittingTitle.minimumScale)
        // Before the first layout.
        #expect(size("Northumberland", width: 0) == nil)
    }
}
