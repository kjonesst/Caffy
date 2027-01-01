import Foundation

/// What one place lookup found.
nonisolated enum PlaceLookupResult: Equatable, Sendable {
    case found(PlaceName)
    /// The lookup worked, but there's no town there (open sea, wilderness).
    /// Remembered, so the place isn't looked up again.
    case notFound
    /// The lookup didn't work (offline, rate-limited). Not remembered, so
    /// it's tried again later.
    case failed

    var name: PlaceName? {
        if case .found(let name) = self { name } else { nil }
    }
}

/// Looks up one place, without any caching. `MapKitPlaceLookup` is the real one.
nonisolated protocol PlaceLookup: Sendable {
    func lookUp(_ coordinate: Coordinate) async -> PlaceLookupResult
}

/// Remembers place names between syncs, so each place is looked up once.
///
/// Places are keyed by coordinates rounded to two decimal places (about
/// 1 km), which is plenty for naming a town. The cache is a small JSON file:
/// it can be thrown away at any time and rebuilt by looking places up again.
/// An actor, because the pipeline runs off the main actor.
actor PlaceNameCache {
    /// One remembered lookup. `name` is `nil` when there was nothing there.
    nonisolated struct Entry: Codable, Equatable, Sendable {
        let name: PlaceName?
    }

    /// Where the cache is saved, or `nil` to keep it in memory only.
    private let fileURL: URL?
    /// Loaded from the file on first use.
    private var entries: [String: Entry]?

    init(fileURL: URL?) {
        self.fileURL = fileURL
    }

    /// The app's cache file, in Application Support.
    nonisolated static var standardFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "PlaceNames.json")
    }

    /// Where the places titles name are kept: the suburbs the photos on eras'
    /// cards were taken in, not the city around them. Apart from the others, so those suburbs
    /// don't count as more places the user has been (see `PlaceNames`).
    nonisolated static var dayFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "DayPlaceNames.json")
    }

    /// The cache key for a coordinate, such as "-33.87,151.21".
    nonisolated static func key(for coordinate: Coordinate) -> String {
        String(format: "%.2f,%.2f", coordinate.latitude, coordinate.longitude)
    }

    func entry(for coordinate: Coordinate) -> Entry? {
        loadedEntries()[Self.key(for: coordinate)]
    }

    /// Every remembered lookup, by key (see `PlaceNames`).
    func allEntries() -> [String: Entry] {
        loadedEntries()
    }

    /// The coordinate a cache key stands for: the inverse of `key(for:)`.
    nonisolated static func coordinate(fromKey key: String) -> Coordinate? {
        let parts = key.split(separator: ",")
        guard parts.count == 2, let latitude = Double(parts[0]), let longitude = Double(parts[1]) else { return nil }
        return Coordinate(latitude: latitude, longitude: longitude)
    }

    func store(_ name: PlaceName?, for coordinate: Coordinate) {
        var all = loadedEntries()
        all[Self.key(for: coordinate)] = Entry(name: name)
        entries = all
        save(all)
    }

    private func loadedEntries() -> [String: Entry] {
        if let entries { return entries }
        let loaded = fileURL
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) }
            ?? [:]
        entries = loaded
        return loaded
    }

    /// Saving can fail (disk full); the cache then just lives in memory.
    private func save(_ all: [String: Entry]) {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(all) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Place names and rounded coordinates of home and trips: locked
        // away while the iPhone is locked, unless Caffy has it open.
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
    }
}

/// A `PlaceNamer` that asks `lookup` only about places it hasn't seen before.
nonisolated struct CachedPlaceNamer<Lookup: PlaceLookup>: PlaceNamer {
    let lookup: Lookup
    let cache: PlaceNameCache

    func known(_ coordinate: Coordinate) async -> PlaceLookupResult? {
        await cache.entry(for: coordinate).map { entry in
            entry.name.map(PlaceLookupResult.found) ?? .notFound
        }
    }

    func lookUp(_ coordinate: Coordinate) async -> PlaceLookupResult {
        if let known = await known(coordinate) { return known }
        let result = await lookup.lookUp(coordinate)
        switch result {
        case .found(let name): await cache.store(name, for: coordinate)
        case .notFound: await cache.store(nil, for: coordinate)
        case .failed: break
        }
        return result
    }
}
