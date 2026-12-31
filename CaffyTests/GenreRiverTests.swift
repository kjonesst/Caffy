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

    @Test func keepsTopEightAndFoldsTheRestIntoOther() {
        let mix = Mix(genreCounts: ["A": 12, "B": 11, "C": 10, "D": 9, "E": 8, "F": 7, "G": 6, "H": 5, "I": 2, "J": 1])
        let river = Self.river(mix, mix)
        #expect(river.bands.map(\.name) == ["A", "B", "C", "D", "E", "F", "G", "H", "Other"])
        #expect(river.bands.last?.isOther == true)
        let total = GenreRiver.totalWidth(songCount: 71)
        #expect(abs(river.width(of: "Other", at: 0.25) - total * 3 / 71) < 0.0001)
    }

    @Test func everyBandHasItsOwnColourWhenTheRiverIsFull() {
        #expect(GenreRiver.maxGenres <= GenreRiver.palette.count)
        let names = (0..<GenreRiver.maxGenres).map { "Genre \($0)" }
        let mix = Mix(genreCounts: Dictionary(uniqueKeysWithValues: names.map { ($0, 1) }))
        let river = Self.river(mix, mix)
        #expect(Set(river.bands.compactMap(\.paletteIndex)).count == GenreRiver.maxGenres)
        #expect(river.bands.filter(\.isOther).isEmpty)
    }

    @Test func noOtherBandWhenEveryGenreFits() {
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

    // MARK: - Songs filed under "Other"

    @Test func genreCalledOtherJoinsTheRiversOwnOtherBand() {
        // Big enough to rank first, but it's never a band of its own.
        let mix = Mix(genreCounts: ["Other": 10, "other": 5, "Trance": 4, "Folk": 1])
        let river = Self.river(mix, mix)
        #expect(river.bands.map(\.name) == ["Trance", "Folk", "Other"])
        #expect(river.bands.map(\.isOther) == [false, false, true])
        // Nothing is counted twice: the bands add up to the river's width.
        let total = GenreRiver.totalWidth(songCount: 20)
        #expect(abs(river.widths(at: 0.25).reduce(0, +) - total) < 0.0001)
        #expect(abs(river.width(of: "Other", at: 0.25) - total * 15 / 20) < 0.0001)
    }

    @Test func riverOfOnlyOtherStillFlows() {
        let river = Self.river(Mix(genreCounts: ["Other": 3]), Mix(songs: []))
        #expect(river.bands.map(\.name) == ["Other"])
        #expect(river.spokenSummary == "Other genres")
        #expect(river.width(of: "Other", at: 0.25) > 0)
    }

    // MARK: - Tapping

    @Test func tapsCountOnTheRiverAndNotBesideIt() throws {
        let mix = Mix(genreCounts: ["Trance": 30, "Folk": 10])
        let river = Self.river(mix, mix)
        for t in [0, 0.3, 0.7, 1] {
            let edges = GenreRiver.edges(widths: river.widths(at: t), at: t)
            let left = try #require(edges.first?.left)
            let right = try #require(edges.last?.right)
            #expect(river.contains(x: (left + right) / 2, at: t))
            #expect(river.contains(x: left + 1, at: t))
            #expect(river.contains(x: right - 1, at: t))
            #expect(!river.contains(x: left - 20, at: t))
            #expect(!river.contains(x: right + 20, at: t))
        }
        #expect(!river.contains(x: GenreRiver.centreX, at: -0.1))
        #expect(!river.contains(x: GenreRiver.centreX, at: 1.1))
    }

    @Test func narrowestRiverIsStillEasyToTap() throws {
        // An era with no genres of its own is drawn at the narrowest.
        let river = Self.river(Mix(genreCounts: ["Trance": 10]), Mix(songs: []))
        let edge = try #require(GenreRiver.edges(widths: river.widths(at: 0.75), at: 0.75).first)
        let middle = (edge.left + edge.right) / 2
        #expect(river.contains(x: middle - 22, at: 0.75))
        #expect(river.contains(x: middle + 22, at: 0.75))
    }

    @Test func riverWithNoBandsIgnoresTaps() {
        let river = Self.river(Mix(songs: []), Mix(songs: []))
        #expect(!river.contains(x: GenreRiver.centreX, at: 0.5))
    }

    // MARK: - Ripple

    private static func ripple(age: Double) -> GenreRiver.Ripple {
        GenreRiver.Ripple(y: 400, height: 800, age: age)
    }

    /// The most the ripple moves anything within `points` of the tap, or
    /// beyond it.
    private static func biggest(_ ripple: GenreRiver.Ripple, where isIncluded: (Double) -> Bool) -> Double {
        stride(from: 0.0, through: 800, by: 1)
            .filter { isIncluded(abs($0 - 400)) }
            .map { abs(ripple.swell(at: $0 / 800)) }
            .max() ?? 0
    }

    @Test func rippleSpreadsFromTheTap() {
        let early = Self.ripple(age: 0.1)
        let reach = 0.1 * GenreRiver.Ripple.speed
        #expect(Self.biggest(early) { $0 < reach } > 0.02)
        #expect(Self.biggest(early) { $0 > reach + 1 } == 0)
        // Later it has travelled further, the same both ways.
        let later = Self.ripple(age: 0.5)
        #expect(Self.biggest(later) { $0 > reach + 100 } > 0.02)
        #expect(abs(later.swell(at: 0.4) - later.swell(at: 0.6)) < 0.0001)
    }

    @Test func rippleDiesAway() {
        #expect(Self.biggest(Self.ripple(age: 0)) { _ in true } == 0)
        #expect(Self.biggest(Self.ripple(age: 1.1)) { _ in true } < 0.03)
        #expect(Self.biggest(Self.ripple(age: GenreRiver.Ripple.duration)) { _ in true } == 0)
    }

    @Test func ripplingBandsStaySideBySide() {
        let widths = [40.0, 60, 20, 5]
        var flow = GenreRiver.Flow()
        for age in stride(from: 0.05, to: GenreRiver.Ripple.duration, by: 0.05) {
            flow.ripple = Self.ripple(age: age)
            for t in stride(from: 0.0, through: 1, by: 0.02) {
                let edges = GenreRiver.edges(widths: widths, at: t, flow: flow)
                #expect(zip(edges, edges.dropFirst()).allSatisfy { $0.right == $1.left })
                #expect(edges.allSatisfy { $0.right > $0.left })
            }
        }
    }
}
