import Foundation
import Testing
@testable import Caffy

/// Tests for `GenreRiver`, the Library's river built from each era's genres.
struct GenreRiverTests {
    private typealias Mix = GenreRiver.EraMix

    private static func song(_ id: String, genre: String?) -> EraSong {
        EraSong(song: Song(id: id, title: id, artist: "Artist", genre: genre), evidence: .nearPlay, score: 1)
    }

    /// Two eras at notches 200 and 600 on an 800-point river.
    private static func river(_ newest: Mix, _ oldest: Mix) -> GenreRiver {
        GenreRiver(eras: [newest, oldest], notches: [200, 600], height: 800)
    }

    @Test func mixCountsGenresAndSkipsSongsWithoutOne() {
        let mix = Mix(songs: [
            Self.song("a", genre: "Trance"),
            Self.song("b", genre: "Trance"),
            Self.song("c", genre: "Folk"),
            Self.song("d", genre: nil),
            Self.song("e", genre: "  ")
        ])
        #expect(mix.genreCounts == ["Trance": 2, "Folk": 1])
        #expect(mix.songCount == 3)
    }

    @Test func savedCountsAreSortedAndComeBackTheSame() {
        let mix = Mix(genreCounts: ["Trance": 2, "Folk": 1, "Chillout": 4])
        #expect(mix.saved.map(\.genre) == ["Chillout", "Folk", "Trance"])
        #expect(Mix(saved: mix.saved) == mix)
    }

    @Test func keepsTopFiveAndFoldsTheRestIntoOther() {
        let mix = Mix(genreCounts: ["A": 9, "B": 8, "C": 7, "D": 6, "E": 5, "F": 2, "G": 1])
        let river = Self.river(mix, mix)
        #expect(river.bands.map(\.name) == ["A", "B", "C", "D", "E", "Other"])
        #expect(river.bands.last?.isOther == true)
        let total = GenreRiver.totalWidth(songCount: 38)
        #expect(abs(river.width(of: "Other", at: 0.25) - total * 3 / 38) < 0.0001)
    }

    @Test func noOtherBandWithFiveGenresOrFewer() {
        let river = Self.river(Mix(genreCounts: ["Trance": 3, "Folk": 1]), Mix(genreCounts: ["Chillout": 2]))
        #expect(river.bands.filter(\.isOther).isEmpty)
        #expect(Set(river.bands.map(\.name)) == ["Trance", "Folk", "Chillout"])
    }

    @Test func ranksBySharesSoOneBigEraDoesNotDrownTheRest() {
        let big = Mix(genreCounts: ["Pop": 100])
        let smallA = Mix(genreCounts: ["Jazz": 1])
        let smallB = Mix(genreCounts: ["Jazz": 1])
        let river = GenreRiver(eras: [big, smallA, smallB], notches: [200, 500, 800], height: 1000)
        #expect(river.bands.first?.name == "Jazz")
    }

    @Test func widthsAtEachEraMatchItsShares() {
        let newest = Mix(genreCounts: ["Trance": 3, "Folk": 1])
        let oldest = Mix(genreCounts: ["Folk": 2])
        let river = Self.river(newest, oldest)
        let newTotal = GenreRiver.totalWidth(songCount: 4)
        let oldTotal = GenreRiver.totalWidth(songCount: 2)

        #expect(river.stops == [0, 0.25, 0.75, 1])
        #expect(abs(river.width(of: "Trance", at: 0.25) - newTotal * 0.75) < 0.0001)
        #expect(abs(river.width(of: "Folk", at: 0.25) - newTotal * 0.25) < 0.0001)
        #expect(river.width(of: "Trance", at: 0.75) == 0)
        #expect(abs(river.width(of: "Folk", at: 0.75) - oldTotal) < 0.0001)
        // The top holds the newest era's mix, the bottom the oldest's.
        for (a, b) in zip(river.widths(at: 0), river.widths(at: 0.25)) {
            #expect(abs(a - b) < 0.0001)
        }
        for (a, b) in zip(river.widths(at: 1), river.widths(at: 0.75)) {
            #expect(abs(a - b) < 0.0001)
        }
    }

    @Test func moreSongsMakeAWiderRiverWithinLimits() {
        #expect(GenreRiver.totalWidth(songCount: 0) == GenreRiver.narrowest)
        #expect(GenreRiver.totalWidth(songCount: 5) < GenreRiver.totalWidth(songCount: 20))
        #expect(GenreRiver.totalWidth(songCount: 10_000) == GenreRiver.widest)
    }

    @Test func eraWithoutGenresBorrowsItsNeighbourAtTheNarrowest() {
        let river = Self.river(Mix(genreCounts: ["Trance": 10]), Mix(songs: []))
        #expect(abs(river.width(of: "Trance", at: 0.75) - GenreRiver.narrowest) < 0.0001)
    }

    @Test func noGenresAnywhereDrawsNothing() {
        let river = Self.river(Mix(songs: []), Mix(songs: []))
        #expect(river.bands.isEmpty)
        #expect(river.spokenSummary == "No genres yet")
        #expect(GenreRiver(eras: [], notches: [], height: 0).bands.isEmpty)
    }

    @Test func coloursAreStableAndUniqueAmongBands() {
        let genres = ["Trance", "Chillout", "Progressive", "Drum & bass", "Classic rock"]
        let first = GenreRiver.paletteIndices(for: genres)
        #expect(first == GenreRiver.paletteIndices(for: genres))
        #expect(Set(first.values).count == genres.count)

        // A genre on its own always starts from the same colour.
        let alone = GenreRiver.paletteIndices(for: ["Trance"])["Trance"]
        #expect(alone == StableHash.index(for: "trance", count: GenreRiver.palette.count))
        #expect(first["Trance"] == alone)

        let river = Self.river(Mix(genreCounts: ["Trance": 2, "Folk": 2]), Mix(genreCounts: ["Folk": 1]))
        #expect(river.bands.allSatisfy { $0.paletteIndex != nil })
    }

    @Test func labelsSitBetweenErasAndSkipNarrowBands() {
        let newest = Mix(genreCounts: ["Trance": 30, "Folk": 1])
        let oldest = Mix(genreCounts: ["Trance": 30, "Folk": 1])
        let river = Self.river(newest, oldest)
        let trance = river.bands.first { $0.name == "Trance" }
        let folk = river.bands.first { $0.name == "Folk" }
        // Midpoints between stops, never on an era's notch.
        #expect([0.125, 0.5, 0.875].contains(trance?.labelPosition ?? -1))
        #expect(folk?.labelPosition == nil)
    }

    @Test func blendRunsFromOneRiverToTheOther() {
        let a = Self.river(Mix(genreCounts: ["Trance": 4, "Folk": 4]), Mix(genreCounts: ["Folk": 4]))
        let b = Self.river(Mix(genreCounts: ["Trance": 4, "Jazz": 4]), Mix(genreCounts: ["Jazz": 4]))

        let start = GenreRiver.blend(a, b, progress: 0)
        let end = GenreRiver.blend(a, b, progress: 1)
        let names = start.bands.map(\.name)
        #expect(Set(names) == ["Trance", "Folk", "Jazz"])

        for t in [0, 0.2, 0.5, 0.9] {
            let startWidths = Dictionary(uniqueKeysWithValues: zip(names, start.widths(at: t)))
            let endWidths = Dictionary(uniqueKeysWithValues: zip(names, end.widths(at: t)))
            for name in names {
                #expect(abs((startWidths[name] ?? -1) - a.width(of: name, at: t)) < 0.0001)
                #expect(abs((endWidths[name] ?? -1) - b.width(of: name, at: t)) < 0.0001)
            }
        }
        // Folk is leaving, Jazz arriving: halfway, each is half its width.
        let middle = Dictionary(uniqueKeysWithValues: zip(names, GenreRiver.blend(a, b, progress: 0.5).widths(at: 0.25)))
        #expect(abs((middle["Folk"] ?? 0) - a.width(of: "Folk", at: 0.25) / 2) < 0.0001)
        #expect(abs((middle["Jazz"] ?? 0) - b.width(of: "Jazz", at: 0.25) / 2) < 0.0001)
    }

    @Test func edgesSitSideBySideAroundTheMiddle() {
        let widths = [40.0, 60, 20]
        let edges = GenreRiver.edges(widths: widths, at: 0)
        #expect(edges.count == 3)
        #expect(edges[0].right == edges[1].left)
        #expect(edges[1].right == edges[2].left)
        #expect(abs((edges[0].left + edges[2].right) / 2 - GenreRiver.centreX) < 0.0001)
    }

    @Test func spokenSummaryNamesTheBiggestGenresFirst() {
        let river = Self.river(Mix(genreCounts: ["Trance": 5, "Folk": 2]), Mix(genreCounts: ["Trance": 5, "Chillout": 1]))
        #expect(river.spokenSummary == "Mostly Trance, then Folk and Chillout")
    }
}
