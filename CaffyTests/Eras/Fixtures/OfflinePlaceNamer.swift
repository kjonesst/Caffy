import Foundation
@testable import Caffy

/// A `PlaceNamer` that never finds a name, like an offline phone.
struct OfflinePlaceNamer: PlaceNamer {
    func known(_ coordinate: Coordinate) async -> PlaceLookupResult? { nil }
    func lookUp(_ coordinate: Coordinate) async -> PlaceLookupResult { .failed }
}

/// A `PlaceNamer` like the app's: places have to be looked up before they're
/// known. A test decides whether lookups work, and can hold them up.
actor LookupPlaceNamer: PlaceNamer {
    private let places: SamplePlaceNamer
    private var isOnline: Bool
    private var isHeld = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var remembered: [Coordinate: PlaceLookupResult] = [:]
    /// Every lookup made, in order.
    private(set) var lookups: [Coordinate] = []

    init(isOnline: Bool, places: SamplePlaceNamer = SamplePlaceNamer()) {
        self.isOnline = isOnline
        self.places = places
    }

    func goOnline() { isOnline = true }

    /// Lookups from now on wait for `release()`.
    func hold() { isHeld = true }

    func release() {
        isHeld = false
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func known(_ coordinate: Coordinate) async -> PlaceLookupResult? { remembered[coordinate] }

    func lookUp(_ coordinate: Coordinate) async -> PlaceLookupResult {
        if let known = remembered[coordinate] { return known }
        lookups.append(coordinate)
        if isHeld { await withCheckedContinuation { waiting.append($0) } }
        guard isOnline else { return .failed }
        let result = await places.lookUp(coordinate)
        remembered[coordinate] = result
        return result
    }
}

extension PlaceNamer {
    /// The place's name, looked up if need be, or `nil` when there's none.
    func name(for coordinate: Coordinate) async -> PlaceName? {
        if case .found(let name) = await lookUp(coordinate) { name } else { nil }
    }
}
