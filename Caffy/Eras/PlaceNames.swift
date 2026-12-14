import Foundation

/// The place names Caffy has already looked up, for naming an era's place or
/// a photo's after the eras are saved.
///
/// The pipeline names places by cluster: it looks up each cluster's centre
/// (a home, or a trip's stop) and keeps the name in `PlaceNameCache`. Eras
/// don't keep the name, and real eras have no `Place` objects (only sample
/// data does), so this reads the cache instead. An era's saved centre is a
/// cluster centre, so it's found exactly. A photo's own coordinate isn't, so
/// it takes the nearest named centre within a cluster's radius.
///
/// A snapshot: read it once, use it for many lookups. Nothing here asks
/// Apple Maps.
nonisolated struct PlaceNames: Sendable {
    struct Named: Sendable {
        let coordinate: Coordinate
        let name: PlaceName
    }

    static let empty = PlaceNames(named: [], byKey: [:])

    /// A coordinate this close to a named centre is in its place, as the
    /// pipeline's clusters are.
    static let radius = EraBuildConfig.standard.placeClusterRadius

    private let named: [Named]
    private let byKey: [String: PlaceName]

    private init(named: [Named], byKey: [String: PlaceName]) {
        self.named = named
        self.byKey = byKey
    }

    /// From cache entries, keyed as `PlaceNameCache.key(for:)` writes them.
    init(entries: [String: PlaceNameCache.Entry]) {
        var named: [Named] = []
        var byKey: [String: PlaceName] = [:]
        for (key, entry) in entries {
            guard let name = entry.name, let coordinate = PlaceNameCache.coordinate(fromKey: key) else { continue }
            named.append(Named(coordinate: coordinate, name: name))
            byKey[key] = name
        }
        self.init(named: named, byKey: byKey)
    }

    /// The app's cached names.
    static func load(from cache: PlaceNameCache = PlaceNameCache(fileURL: PlaceNameCache.standardFileURL)) async -> PlaceNames {
        PlaceNames(entries: await cache.allEntries())
    }

    var isEmpty: Bool { named.isEmpty }

    /// The name of the place at `coordinate`: an exact match for a cluster
    /// centre, or else the nearest named one within `radius`.
    func name(at coordinate: Coordinate) -> PlaceName? {
        if let exact = byKey[PlaceNameCache.key(for: coordinate)] { return exact }
        var best: (distance: Double, name: PlaceName)?
        for place in named {
            let distance = place.coordinate.distance(to: coordinate)
            if distance <= Self.radius, distance < (best?.distance ?? .infinity) {
                best = (distance, place.name)
            }
        }
        return best?.name
    }
}
