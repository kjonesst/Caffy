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

    /// Everywhere to look up, in order.
    var lookups: [Coordinate] { places + [home].compactMap { $0 } }

    /// Writes the era's title again in `titles`, given what the lookups found.
    func name(in titles: inout EraTitles, from results: [Coordinate: PlaceLookupResult], narrator: TemplateNarrator) {
        func name(_ place: Coordinate) -> PlaceName? {
            if case .found(let name) = results[place] { name } else { nil }
        }
        titles.setPlaces(of: id, to: places.compactMap(name), home: home.flatMap(name), narrator: narrator)
    }

    /// Whether some places still have to be looked up (again).
    func hasUnknownPlaces(in results: [Coordinate: PlaceLookupResult]) -> Bool {
        lookups.contains { results[$0] == nil || results[$0] == .failed }
    }
}
