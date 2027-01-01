import Foundation

/// An era whose title was written before all its places had been looked up.
///
/// Looking places up takes a second or more each, and fails offline, so eras
/// are saved without waiting for it. This says which places to look up; with
/// their names, `EraTitles` can write the title again without running the
/// pipeline again.
nonisolated struct UnnamedEra: Equatable, Sendable {
    let id: String
    /// Everywhere the era was: home, or a trip's stops as they were visited.
    let places: [Coordinate]
    /// Where the user lived at the time, when the title depends on whether
    /// that's in the same country (see `EraFacts.homeCluster(ofTrip:to:home:)`).
    var home: Coordinate? = nil
    /// Where its card's photos were taken, which is what its title can name
    /// (see `EraPreview`). Looked up with the pipeline's `dayNamer`, apart
    /// from the others.
    var shown: [Coordinate] = []

    /// Everywhere to look up, in order, except `shown`.
    var lookups: [Coordinate] { places + [home].compactMap { $0 } }

    /// Writes the era's title again in `titles`, given what the lookups found.
    /// `shownResults` is what the ones for `shown` did. Nothing changes until
    /// every place has been looked up, so an era isn't renamed twice.
    func name(
        in titles: inout EraTitles, from results: [Coordinate: PlaceLookupResult],
        shownResults: [Coordinate: PlaceLookupResult] = [:], narrator: TemplateNarrator
    ) {
        guard !hasUnknownPlaces(in: results, shownResults: shownResults) else { return }
        titles.setPlaces(
            of: id, stops: places.compactMap { results[$0]?.name }, home: home.flatMap { results[$0]?.name },
            shown: shownResults, narrator: narrator
        )
    }

    /// Whether some places still have to be looked up (again).
    func hasUnknownPlaces(in results: [Coordinate: PlaceLookupResult], shownResults: [Coordinate: PlaceLookupResult] = [:]) -> Bool {
        lookups.contains(where: results.isMissing) || shown.contains(where: shownResults.isMissing)
    }
}
