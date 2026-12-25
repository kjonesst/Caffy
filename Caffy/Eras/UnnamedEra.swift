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

    struct Day: Equatable, Sendable {
        /// Where its photos were taken. Looked up with the pipeline's
        /// `dayNamer`, apart from the other places.
        var place: Coordinate?
        /// The places of the trip just before it, and home at the time.
        var tripPlaces: [Coordinate] = []
        var tripHome: Coordinate?
    }

    /// Everywhere to look up, in order, except the day's own place.
    var lookups: [Coordinate] { places + [home].compactMap { $0 } + (day?.tripPlaces ?? []) + [day?.tripHome].compactMap { $0 } }

    /// Writes the era's title again in `titles`, given what the lookups found.
    /// `dayPlace` is what the one for the day's own place did.
    func name(
        in titles: inout EraTitles, from results: [Coordinate: PlaceLookupResult],
        dayPlace: PlaceLookupResult? = nil, narrator: TemplateNarrator
    ) {
        func name(_ place: Coordinate) -> PlaceName? { results[place]?.name }
        let dayNames = day.map { day in
            EraTitles.DayNames(
                place: dayPlace?.name?.locality,
                tripName: EraFacts.tripName(places: day.tripPlaces.compactMap(name), home: day.tripHome.flatMap(name)),
                isComplete: !hasUnknownPlaces(in: results, dayPlace: dayPlace)
            )
        }
        titles.setPlaces(of: id, to: places.compactMap(name), home: home.flatMap(name), day: dayNames, narrator: narrator)
    }

    /// Whether some places still have to be looked up (again).
    func hasUnknownPlaces(in results: [Coordinate: PlaceLookupResult], dayPlace: PlaceLookupResult? = nil) -> Bool {
        if day?.place != nil, dayPlace == nil || dayPlace == .failed { return true }
        return lookups.contains { results[$0] == nil || results[$0] == .failed }
    }
}
