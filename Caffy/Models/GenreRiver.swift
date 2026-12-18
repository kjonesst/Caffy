import SwiftUI

/// How the user's listening has split between genres over time, built from
/// the genres in each era's playlist.
///
/// Each era sets the river's shape at its notch on the ruler: one band per
/// genre, as wide as that genre's share of the era's songs. Between eras the
/// widths ease smoothly from one mix to the next. The five biggest genres
/// across all eras get their own band; the rest share one "Other" band.
///
/// Plain values with no views, so it stays easy to test. Motion (`Flow`) is
/// applied when the edges are worked out, so animating never rebuilds this.
nonisolated struct GenreRiver: Equatable {
    /// The genres in one era's playlist.
    struct EraMix: Equatable {
        /// Songs per genre. Songs with no genre are left out.
        var genreCounts: [String: Int]

        init(genreCounts: [String: Int]) {
            self.genreCounts = genreCounts.filter { $0.value > 0 }
        }

        /// From counts saved on an era (see `Era.genreCounts`).
        init(saved: [GenreCount]) {
            self.init(genreCounts: Dictionary(saved.map { ($0.genre, $0.songs) }, uniquingKeysWith: +))
        }

        init(songs: [EraSong]) {
            var counts: [String: Int] = [:]
            for entry in songs {
                guard let genre = entry.song.genre?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !genre.isEmpty else { continue }
                counts[genre, default: 0] += 1
            }
            self.init(genreCounts: counts)
        }

        /// The counts as an era saves them: sorted by genre, so the same
        /// counts are always saved the same way.
        var saved: [GenreCount] {
            genreCounts.map { GenreCount(genre: $0.key, songs: $0.value) }.sorted { $0.genre < $1.genre }
        }

        /// Songs that have a genre.
        var songCount: Int { genreCounts.values.reduce(0, +) }

        /// Each genre's share of the songs that have one.
        var shares: [String: Double] {
            let total = Double(songCount)
            guard total > 0 else { return [:] }
            return genreCounts.mapValues { Double($0) / total }
        }
    }

    /// One genre's stream through the river.
    struct Band: Equatable {
        let name: String
        /// Which of `palette` the band is painted with, or `nil` for "Other".
        let paletteIndex: Int?
        /// The band's width at each of the river's `stops`, in points on a
        /// 390-point-wide screen.
        let widths: [Double]
        /// How far down the river the name sits, from 0 to 1, or `nil` when
        /// the band is never wide enough to hold it.
        let labelPosition: Double?

        var isOther: Bool { paletteIndex == nil }
        var fill: Color { paletteIndex.map { GenreRiver.palette[$0].fill } ?? GenreRiver.otherTone.fill }
        var ink: Color { paletteIndex.map { GenreRiver.palette[$0].ink } ?? GenreRiver.otherTone.ink }
    }

    /// How the river is moving right now. `still` draws it at rest.
    struct Flow {
        /// Seconds of constant flow. Hold it steady to stop the flow.
        var time = 0.0
        /// How far the page has scrolled, in points.
        var scroll = 0.0
        /// How far the river leans sideways while scrolling, in points.
        var lean = 0.0
        /// How much band edges breathe, as a fraction of their width.
        var breathing = 0.0
        /// The river position at the middle of the screen, and how far either
        /// side of it bands gently swell. `nil` swells nothing.
        var focus: (t: Double, span: Double)?

        static let still = Flow()

        /// Where the river's meander is, in radians.
        var phase: Double { time * 0.25 + scroll * 0.0022 }
    }

    /// Dark names on light bands: `Theme.ink`, written out because `Theme`
    /// belongs to the main actor.
    private static let darkInk = Color(hex: 0x1C1C1C)
    /// Light names on dark bands: `Theme.card`.
    private static let lightInk = Color(hex: 0xFBF7EE)

    /// The colours a genre can be painted, from the icon and the era colours.
    /// The first five alternate dark and light so neighbours stand apart.
    /// Every name passes 4.5:1 on its band (see `GenreRiverContrastTests`).
    static let palette: [(fill: Color, ink: Color)] = [
        (Color(hex: 0x2B3A55), lightInk), // navy
        (Color(hex: 0x7FB7A4), darkInk), // sleeve teal
        (Color(hex: 0xE5533D), darkInk), // record red
        (Color(hex: 0x5A5B2E), lightInk), // olive
        (Color(hex: 0xF2B545), darkInk), // sunset mustard
        (Color(hex: 0x5B2E2A), lightInk), // oxblood
        (Color(hex: 0x2F6B5B), lightInk), // deep teal
        (Color(hex: 0xD9822B), darkInk) // orange
    ]
    /// The quiet hairline tone for the genres too small for a band of their own.
    static let otherTone = (fill: Color(hex: 0xD9CDB6), ink: darkInk)

    static let otherName = "Other"
    /// Genres with a band of their own; the rest go into "Other".
    static let maxGenres = 5
    /// The river's width for an era with few songs, and with many, on a
    /// 390-point width.
    static let narrowest = 40.0
    static let widest = 230.0
    /// An era with this many songs that have a genre fills `widest`.
    static let fullSongCount = 40.0
    /// A band narrower than this where its name would sit gets no name.
    static let minimumLabelWidth = 44.0
    /// The middle of the screen on the 390-point width.
    static let centreX = 195.0

    /// Positions down the river, from 0 (now) to 1 (the bottom).
    let stops: [Double]
    /// Biggest genre first, with "Other" last.
    let bands: [Band]

    /// - Parameters:
    ///   - eras: Each era's genres, newest first, the same order as `notches`.
    ///   - notches: Each era's notch on the ruler (see `RiverLayout`).
    ///   - height: The river's full height (see `RiverLayout`).
    init(eras: [EraMix], notches: [Double], height: Double) {
        let count = min(eras.count, notches.count)
        guard count > 0, height > 0 else {
            stops = [0, 1]
            bands = []
            return
        }
        let eras = Array(eras.prefix(count))
        let ranked = Self.rankedGenres(eras)
        guard !ranked.isEmpty else {
            stops = [0, 1]
            bands = []
            return
        }

        let kept = Array(ranked.prefix(Self.maxGenres))
        let keptSet = Set(kept)
        let filled = Self.fillingGaps(eras)

        // Each era's widths per band name, with the rest folded into "Other".
        var eraWidths: [[String: Double]] = []
        for (index, era) in eras.enumerated() {
            let shares = filled[index]
            let total = Self.totalWidth(songCount: era.songCount)
            var widths: [String: Double] = [:]
            for (genre, share) in shares {
                let name = keptSet.contains(genre) ? genre : Self.otherName
                widths[name, default: 0] += share * total
            }
            eraWidths.append(widths)
        }
        let hasOther = eraWidths.contains { ($0[Self.otherName] ?? 0) > 0 }
        let names = kept + (hasOther ? [Self.otherName] : [])

        // A stop at the top (now) and bottom hold the nearest era's mix.
        var stops = [0.0]
        var stopWidths = [eraWidths[0]]
        for (index, notch) in notches.prefix(count).enumerated() {
            let t = notch / height
            guard t > stops[stops.count - 1], t < 1 else { continue }
            stops.append(t)
            stopWidths.append(eraWidths[index])
        }
        stops.append(1)
        stopWidths.append(eraWidths[count - 1])
        self.stops = stops

        let colours = Self.paletteIndices(for: kept)
        self.bands = names.map { name in
            let widths = stopWidths.map { $0[name] ?? 0 }
            return Band(
                name: name,
                paletteIndex: colours[name],
                widths: widths,
                labelPosition: Self.labelPosition(name: name, widths: widths, stops: stops)
            )
        }
    }

    // MARK: - Shape

    /// Every band's width at position `t`, easing smoothly between stops.
    func widths(at t: Double) -> [Double] {
        let (index, eased) = segment(at: t)
        return bands.map { band in
            band.widths[index] + (band.widths[index + 1] - band.widths[index]) * eased
        }
    }

    /// One band's width at position `t`, or 0 for a genre not in the river.
    func width(of name: String, at t: Double) -> Double {
        guard let band = bands.first(where: { $0.name == name }) else { return 0 }
        let (index, eased) = segment(at: t)
        return band.widths[index] + (band.widths[index + 1] - band.widths[index]) * eased
    }

    /// The stop just above `t`, and how far to the next one, eased.
    private func segment(at t: Double) -> (index: Int, eased: Double) {
        var index = 0
        while index < stops.count - 2 && t > stops[index + 1] {
            index += 1
        }
        let span = stops[index + 1] - stops[index]
        let progress = span > 0 ? min(1, max(0, (t - stops[index]) / span)) : 0
        return (index, (1 - cos(.pi * progress)) / 2)
    }

    /// The left and right edge of every band at position `t`, on a 390-point
    /// width. The whole river sways around the middle of the screen, and
    /// `flow` sets how it moves.
    static func edges(widths: [Double], at t: Double, flow: Flow = .still) -> [(left: Double, right: Double)] {
        var widths = widths
        var swell = 1.0
        if let focus = flow.focus, focus.span > 0 {
            let distance = (t - focus.t) / focus.span
            swell += 0.04 * exp(-distance * distance)
        }
        for index in widths.indices {
            let breath = flow.breathing * sin(flow.time * 0.6 + t * 11 + Double(index) * 1.7)
            widths[index] *= swell * (1 + breath)
        }

        let lean = flow.lean * sin(t * 4 + flow.phase * 0.5)
        let centre = centreX + sin(t * 8.5 + flow.phase) * 16 + lean
        var x = centre - widths.reduce(0, +) / 2
        return widths.map { width in
            defer { x += width }
            return (left: x, right: x + width)
        }
    }

    /// Spoken by VoiceOver, such as "Mostly Trance, then Chillout and Folk".
    var spokenSummary: String {
        let names = bands.filter { !$0.isOther }.map(\.name)
        guard let top = names.first else { return "No genres yet" }
        let rest = names.dropFirst()
        guard !rest.isEmpty else { return "Mostly \(top)" }
        return "Mostly \(top), then \(Array(rest).formatted(.list(type: .and)))"
    }

    // MARK: - Building

    /// Genres by their share summed over every era, biggest first, then by
    /// name. Summing shares rather than songs keeps one huge era from
    /// drowning out the others.
    private static func rankedGenres(_ eras: [EraMix]) -> [String] {
        var score: [String: Double] = [:]
        for era in eras {
            for (genre, share) in era.shares {
                score[genre, default: 0] += share
            }
        }
        return score
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map(\.key)
    }

    /// Each era's shares, with an era that has no genres borrowing the
    /// nearest era's mix, so the river narrows there rather than breaking.
    private static func fillingGaps(_ eras: [EraMix]) -> [[String: Double]] {
        let shares = eras.map(\.shares)
        return shares.indices.map { index in
            guard shares[index].isEmpty else { return shares[index] }
            for distance in 1..<max(2, shares.count) {
                for neighbour in [index - distance, index + distance] where shares.indices.contains(neighbour) {
                    if !shares[neighbour].isEmpty { return shares[neighbour] }
                }
            }
            return [:]
        }
    }

    /// The river's whole width for an era, growing with its songs.
    static func totalWidth(songCount: Int) -> Double {
        let fullness = min(1, log1p(Double(songCount)) / log1p(fullSongCount))
        return narrowest + (widest - narrowest) * fullness
    }

    /// Each genre's colour, biggest genre first. A genre always starts from
    /// the same colour; if a bigger genre already has it, it takes the next
    /// free one.
    static func paletteIndices(for genres: [String]) -> [String: Int] {
        var taken = Set<Int>()
        var indices: [String: Int] = [:]
        for genre in genres {
            var index = StableHash.index(for: genre.lowercased(), count: palette.count)
            while taken.contains(index) && taken.count < palette.count {
                index = (index + 1) % palette.count
            }
            taken.insert(index)
            indices[genre] = index
        }
        return indices
    }

    /// Where a band's name sits: halfway between the stops where the band is
    /// widest, clear of the prints at the notches. `nil` if never wide enough.
    private static func labelPosition(name: String, widths: [Double], stops: [Double]) -> Double? {
        let needed = max(minimumLabelWidth, Double(name.count) * 5)
        var best: (t: Double, width: Double)?
        for index in 0..<(stops.count - 1) {
            // Halfway between two stops the cosine easing is exactly halfway.
            let width = (widths[index] + widths[index + 1]) / 2
            let t = (stops[index] + stops[index + 1]) / 2
            if width >= needed, width > (best?.width ?? 0) {
                best = (t, width)
            }
        }
        return best?.t
    }
}

/// How many of an era's playlist songs belong to one genre.
nonisolated struct GenreCount: Codable, Hashable, Sendable {
    var genre: String
    var songs: Int
}

extension GenreRiver {
    /// Partway between two rivers, for animating a change. Bands are matched
    /// by genre: one in only one river grows from, or shrinks to, nothing.
    struct Blend {
        let from: GenreRiver
        let to: GenreRiver
        /// 0 is `from`, 1 is `to`.
        let progress: Double

        /// `to`'s bands, then any that are leaving, placed before "Other".
        let bands: [Band]

        init(from: GenreRiver, to: GenreRiver, progress: Double) {
            self.from = from
            self.to = to
            self.progress = min(1, max(0, progress))
            let arriving = Set(to.bands.map(\.name))
            let leaving = from.bands.filter { !arriving.contains($0.name) }
            var bands = to.bands
            let otherIndex = bands.firstIndex(where: \.isOther) ?? bands.endIndex
            bands.insert(contentsOf: leaving.filter { !$0.isOther }, at: otherIndex)
            if let other = leaving.first(where: \.isOther) {
                bands.append(other)
            }
            self.bands = bands
        }

        /// Every band's width at `t`, in the order of `bands`.
        func widths(at t: Double) -> [Double] {
            if progress >= 1 && bands.count == to.bands.count { return to.widths(at: t) }
            return bands.map { band in
                let start = from.width(of: band.name, at: t)
                let end = to.width(of: band.name, at: t)
                return start + (end - start) * progress
            }
        }
    }

    /// `a` blended toward `b`: 0 is all `a`, 1 is all `b`.
    static func blend(_ a: GenreRiver, _ b: GenreRiver, progress: Double) -> Blend {
        Blend(from: a, to: b, progress: progress)
    }

    /// This river on its own, with nothing changing.
    var settled: Blend { Blend(from: self, to: self, progress: 1) }
}
