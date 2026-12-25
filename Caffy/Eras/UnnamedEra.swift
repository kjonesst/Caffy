import Foundation

/// An era whose title was written before all its places had been looked up.
///
/// Looking places up takes a second or more each, and fails offline, so eras
/// are saved without waiting for it. This says which places to look up; with
/// their names, `EraTitles` can write the title again without running the
/// pipeline again.
nonisolated struct UnnamedEra: Equatable, Sendable {
    let id: String
    /// Every place the title can mention, in the order it would.
    let places: [Coordinate]
    /// Where the user lived at the time, when the title depends on whether
    /// that's in the same country (see `EraFacts.homeCluster(ofTrip:to:home:)`).
    var home: Coordinate? = nil
    /// What else a one-day era's title can mention.
    var day: Day? = nil
    /// What else a season's title can mention.
    var season: Season? = nil

    struct Season: Equatable, Sendable {
        /// Where the user kept going from home (see `SeasonFacts.visitedPlace`).
        var visited: Coordinate?
        /// It was only a short visit, so it's one of the era's `SpareClues`.
        var isSpare = false
    }

    /// The place to look up with the pipeline's `dayNamer`, apart from the others.
    var ownPlace: Coordinate? { day?.place ?? season?.visited }

    struct Day: Equatable, Sendable {
        /// Where its photos were taken. Looked up with the pipeline's
        /// `dayNamer`, apart from the other places.
        var place: Coordinate?
        /// The places of the trip just before it, and home at the time.
        var tripPlaces: [Coordinate] = []
        var tripHome: Coordinate?
    }

    /// Everywhere to look up, in order, except `ownPlace`.
    var lookups: [Coordinate] { places + [home].compactMap { $0 } + (day?.tripPlaces ?? []) + [day?.tripHome].compactMap { $0 } }

    /// Writes the era's title again in `titles`, given what the lookups found.
    /// `ownPlace` is what the one for `ownPlace` did.
    func name(
        in titles: inout EraTitles, from results: [Coordinate: PlaceLookupResult],
        ownPlace: PlaceLookupResult? = nil, narrator: TemplateNarrator
    ) {
        func name(_ place: Coordinate) -> PlaceName? { results[place]?.name }
        let isComplete = !hasUnknownPlaces(in: results, ownPlace: ownPlace)
        let dayNames = day.map { day in
            EraTitles.DayNames(
                place: ownPlace?.name?.locality,
                tripName: EraFacts.tripName(places: day.tripPlaces.compactMap(name), home: day.tripHome.flatMap(name)),
                isComplete: isComplete
            )
        }
        let seasonNames = season.map { season in
            let visited = ownPlace?.name?.locality
            return EraTitles.SeasonNames(
                visited: season.isSpare ? nil : visited, spareVisited: season.isSpare ? visited : nil, isComplete: isComplete
            )
        }
        titles.setPlaces(
            of: id, to: places.compactMap(name), home: home.flatMap(name), day: dayNames, season: seasonNames, narrator: narrator
        )
    }

    /// Whether some places still have to be looked up (again).
    func hasUnknownPlaces(in results: [Coordinate: PlaceLookupResult], ownPlace: PlaceLookupResult? = nil) -> Bool {
        if self.ownPlace != nil, ownPlace == nil || ownPlace == .failed { return true }
        return lookups.contains { results[$0] == nil || results[$0] == .failed }
    }
}
