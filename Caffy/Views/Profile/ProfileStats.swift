import Foundation
import SwiftData

/// The numbers on the profile's ticket.
nonisolated struct ProfileStats: Equatable, Sendable {
    /// Plays Caffy saw happen (seeded last-played dates aren't counted).
    var playsSaved = 0
    /// When recording began, if it has.
    var recordingSince: Date?
    /// The share of photo moments since recording began that have songs
    /// played near them, or `nil` with no moments since then.
    var soundtrackShare: Double?
    var eras = 0
    var trips = 0
    /// Towns and cities. `nil` while photos have places but none has been
    /// named yet (Caffy names them after a sync, when it's online).
    var places: Int?
    /// Like `places`, for countries.
    var countries: Int?

    /// One photo moment, as the stats need it.
    struct MomentFact: Sendable {
        let date: Date
        /// Songs were played near it (not only the same day).
        let hasNearSongs: Bool
    }

    /// Works the numbers out from plain facts, so they can be tested.
    init(
        observedPlays: Int,
        recordingSince: Date?,
        moments: [MomentFact],
        eraKinds: [EraKind],
        placeNames: Set<String>?,
        countries: Set<String>?
    ) {
        playsSaved = observedPlays
        self.recordingSince = recordingSince
        if let since = recordingSince {
            let recent = moments.filter { $0.date >= since }
            soundtrackShare = recent.isEmpty ? nil : Double(recent.count { $0.hasNearSongs }) / Double(recent.count)
        }
        eras = eraKinds.count
        trips = eraKinds.count { $0 == .trip }
        places = placeNames.map(\.count)
        self.countries = countries.map(\.count)
    }

    init() {}

    /// Reads everything the stats need, off the main actor. Sample eras
    /// (shown before photo access) aren't counted.
    @concurrent
    static func load(container: ModelContainer) async -> ProfileStats {
        let context = ModelContext(container)
        let plays = (try? context.fetch(FetchDescriptor<RecordedPlay>(predicate: #Predicate { !$0.isSeeded }))) ?? []
        var first = FetchDescriptor<LibrarySongState>(sortBy: [SortDescriptor(\.firstSeenAt)])
        first.fetchLimit = 1
        let firstSeen = (try? context.fetch(first))?.first?.firstSeenAt
        // Restored plays can be older than this install's first read.
        let since = [firstSeen, plays.map(\.recordedAt).min()].compactMap { $0 }.min()

        let eras = ((try? context.fetch(FetchDescriptor<Era>())) ?? []).filter { !$0.isSample }
        var moments: [MomentFact] = []
        // One coordinate per cache key (about 1 km), so each spot is read once.
        var coordinates: [String: Coordinate] = [:]
        for era in eras {
            for moment in era.moments {
                moments.append(MomentFact(
                    date: moment.date,
                    hasNearSongs: !moment.songsAreLoose && !(moment.songs ?? []).isEmpty
                ))
                if let latitude = moment.latitude, let longitude = moment.longitude {
                    let coordinate = Coordinate(latitude: latitude, longitude: longitude)
                    coordinates[PlaceNameCache.key(for: coordinate)] = coordinate
                }
            }
        }

        // Each photo is in the nearest place Caffy has named (see
        // `PlaceNames`). Nothing new is asked of Apple Maps here.
        let places = await PlaceNames.load()
        var towns: Set<String> = []
        var countries: Set<String> = []
        for coordinate in coordinates.values {
            guard let name = places.name(at: coordinate) else { continue }
            towns.insert(name.country.map { "\(name.locality), \($0)" } ?? name.locality)
            if let country = name.country { countries.insert(country) }
        }
        // With places but no names yet, the ticket shows a dash, not 0.
        let named = coordinates.isEmpty || !towns.isEmpty

        return ProfileStats(
            observedPlays: plays.count,
            recordingSince: since,
            moments: moments,
            // Only the eras Home and Library show (see `Era.hasSongs`).
            eraKinds: eras.filter(\.hasSongs).map(\.kind),
            placeNames: named ? towns : nil,
            countries: named ? countries : nil
        )
    }
}
