import Foundation

/// A human name for a place, such as "Melbourne".
nonisolated struct PlaceName: Codable, Hashable, Sendable {
    /// The town or city.
    let locality: String
    var region: String? = nil
    var country: String? = nil
}

/// Turns coordinates into place names.
///
/// Tests use a fixed dictionary, while the app uses Apple's reverse geocoding
/// (with a cache).
///
/// Looking a place up can be slow or fail (offline, a lookup limit), so the
/// era pipeline only asks for what's already `known`. Titles leave the other
/// places out until `LibrarySync` has looked them up, after the eras are saved.
nonisolated protocol PlaceNamer: PlaceLookup {
    /// What's already known about the place at `coordinate`, or `nil` when it
    /// has to be looked up. Answers straight away and never uses the network.
    func known(_ coordinate: Coordinate) async -> PlaceLookupResult?
}
