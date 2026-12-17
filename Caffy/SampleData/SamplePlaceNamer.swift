import Foundation

/// A `PlaceNamer` that knows the sample cities, and nothing else. Sample data
/// never needs a real place lookup, so every place is known straight away.
nonisolated struct SamplePlaceNamer: PlaceNamer {
    var places: [SamplePlace] = [.sydney, .melbourne, .hobart, .wollongong]

    func known(_ coordinate: Coordinate) async -> PlaceLookupResult? {
        await lookUp(coordinate)
    }

    func lookUp(_ coordinate: Coordinate) async -> PlaceLookupResult {
        places
            .first { $0.coordinate.distance(to: coordinate) < 25_000 }
            .map { .found(PlaceName(locality: $0.name)) } ?? .notFound
    }
}
