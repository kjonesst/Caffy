import Testing
@testable import Caffy

/// Tests for the card that says which genre each of the river's colours is.
@MainActor
struct RiverKeyTests {
    private static func bands(_ counts: [String: Int]) -> [GenreRiver.Band] {
        GenreRiver(eras: [GenreRiver.EraMix(genreCounts: counts)], notches: [200], height: 800).bands
    }

    private static let many = [
        "A": 12, "B": 11, "C": 10, "D": 9, "E": 8, "F": 7, "G": 6, "H": 5, "I": 2, "J": 1
    ]

    @Test func listsTheRiversBandsInOrderWithOtherLast() {
        let key = RiverKeyPresenter()
        let bands = Self.bands(Self.many)
        key.open(bands, tapY: 300)
        #expect(key.isOpen)
        #expect(key.tapY == 300)
        #expect(key.bands == bands)
        #expect(key.bands.map(\.name) == ["A", "B", "C", "D", "E", "F", "G", "H", "Other"])
        // One line per colour: no two bands look the same.
        #expect(Set(key.bands.map(\.fill)).count == key.bands.count)
    }

    @Test func staysClosedWhenThereAreNoGenres() {
        let key = RiverKeyPresenter()
        key.open([], tapY: 300)
        #expect(!key.isOpen)
    }

    @Test func followsTheRiverOnlyWhileOpen() {
        let key = RiverKeyPresenter()
        key.update(Self.bands(["Trance": 1]))
        #expect(!key.isOpen)

        key.open(Self.bands(["Trance": 1]), tapY: nil)
        key.update(Self.bands(["Folk": 1]))
        #expect(key.bands.map(\.name) == ["Folk"])

        key.update([])
        #expect(!key.isOpen)
    }

    @Test func cardStaysOnScreenAndClearOfTheTabBar() {
        let available = 760.0
        let height = 300.0
        let lowest = available - RiverKeyPlacement.bottomGap - height
        func top(_ tapY: Double?) -> Double {
            RiverKeyPlacement.top(tapY: tapY, cardHeight: height, available: available)
        }
        // Centred on the tap where there's room.
        #expect(top(350) == 200)
        #expect(top(nil) == 230)
        // Pushed back on screen near either end.
        #expect(top(0) == RiverKeyPlacement.topGap)
        #expect(top(available) == lowest)
        // Too tall to fit: the header stays visible.
        #expect(RiverKeyPlacement.top(tapY: 400, cardHeight: 900, available: available) == RiverKeyPlacement.topGap)
    }
}
