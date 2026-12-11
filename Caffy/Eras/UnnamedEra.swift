import Foundation

/// An era whose title was written before all its places had been looked up.
///
/// Looking places up takes a second or more each, and fails offline, so eras
/// are saved without waiting for it. This keeps what's needed to write the
/// title again once the names are in, without running the pipeline again.
nonisolated struct UnnamedEra: Equatable, Sendable {
    /// What the title is written from, with the places known so far.
    let facts: EraFacts
    /// Every place the title can mention, in the order it would.
    let places: [Coordinate]

    var id: String { facts.id }

    /// The title given what looking up `places` found, or `nil` to keep the
    /// one it has, because no place has a name.
    func title(from results: [Coordinate: PlaceLookupResult], narrator: TemplateNarrator) -> String? {
        let names = places.compactMap { place -> String? in
            if case .found(let name) = results[place] { name.locality } else { nil }
        }
        guard !names.isEmpty else { return nil }
        var facts = facts
        facts.placeNames = names
        return narrator.title(for: facts)
    }

    /// Whether some places still have to be looked up (again).
    func hasUnknownPlaces(in results: [Coordinate: PlaceLookupResult]) -> Bool {
        places.contains { results[$0] == nil || results[$0] == .failed }
    }
}
