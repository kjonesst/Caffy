import Foundation
import SwiftData

/// What the last sync was worked out from, so the next one can stop early
/// when nothing has changed.
///
/// The pipeline is a pure function, so the same photos, plays, library and
/// build of Caffy give the same eras, until enough time passes to end or
/// freeze one (`validUntil`).
nonisolated struct SyncRecord: Codable, Equatable, Sendable {
    /// A hash of everything the sync read (see `hash(moments:plays:library:calendar:build:)`).
    let inputs: UInt64
    let savedAt: Date
    /// When the same input could first give different eras.
    let validUntil: Date
    /// What was in the database afterwards. If it's different, the database
    /// was replaced or cleared since.
    let saved: SavedCounts
    /// When a saved song without cover art is next worth looking up. `nil`
    /// until the songs have been checked, or if that failed.
    var artworkCheckDue: Date? = nil

    struct SavedCounts: Codable, Equatable, Sendable {
        var eras: Int
        var moments: Int
    }

    func covers(inputs: UInt64, now: Date) -> Bool {
        self.inputs == inputs && savedAt <= now && now < validUntil
    }

    // MARK: - Keeping it

    private static let key = "lastSyncRecord"

    static func load(from defaults: UserDefaults) -> SyncRecord? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SyncRecord.self, from: $0) }
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    static func clear(in defaults: UserDefaults) {
        defaults.removeObject(forKey: key)
    }

    // MARK: - Working it out

    /// Everything that decides a sync's result, apart from the time and the
    /// frozen eras already saved.
    @concurrent
    static func hash(
        moments: [PhotoMoment],
        plays: [ListeningEvent],
        library: [LibrarySongSnapshot],
        calendar: Calendar,
        build: String
    ) async -> UInt64 {
        var hasher = StableHasher()
        hasher.combine(build)
        hasher.combine("\(calendar.identifier)")
        hasher.combine(calendar.timeZone.identifier)

        hasher.combine(moments.count)
        for moment in moments {
            hasher.combine(moment.id)
            hasher.combine(moment.start)
            hasher.combine(moment.end)
            hasher.combine(moment.photoIDs.count)
            moment.photoIDs.forEach { hasher.combine($0) }
            hasher.combine(moment.coverID)
            hasher.combine(moment.coverAspectRatio)
            hasher.combine(moment.coordinate?.latitude)
            hasher.combine(moment.coordinate?.longitude)
        }
        hasher.combine(plays.count)
        for play in plays {
            hasher.combine(play.song.id)
            hasher.combine(play.song.title)
            hasher.combine(play.song.artist)
            hasher.combine(play.song.genre)
            hasher.combine(play.interval.start)
            hasher.combine(play.interval.end)
            hasher.combine((play.isEstimated ? 1 : 0) + (play.isMatchable ? 2 : 0) + (play.isSeeded ? 4 : 0))
        }
        hasher.combine(library.count)
        for song in library {
            hasher.combine(song.key)
            hasher.combine(song.catalogID)
            hasher.combine(song.title)
            hasher.combine(song.artist)
            hasher.combine(song.genre)
            hasher.combine(song.duration)
            hasher.combine(song.lastPlayedDate)
            hasher.combine(song.playCount)
            hasher.combine(song.dateAdded)
            hasher.combine(song.skipCount)
            hasher.combine(song.albumID.map(String.init))
            hasher.combine(song.albumTitle)
        }
        return hasher.value
    }

    /// When eras built at `now` could next change by themselves: an era that's
    /// still going ends, an ended one freezes, a photo stops being too far
    /// in the future to count, or a new day starts, whichever is first.
    static func validUntil(
        eras: [BuiltEra],
        moments: [PhotoMoment],
        now: Date,
        calendar: Calendar,
        config: EraBuildConfig
    ) -> Date {
        let ends = Dictionary(moments.map { ($0.id, $0.end) }, uniquingKeysWith: { first, _ in first })
        var times = moments.map { $0.start.addingTimeInterval(-config.futureTolerance) }
        for era in eras where !era.isFrozen {
            if let end = era.draft.end {
                times.append(end.addingTimeInterval(config.freezeAfter))
            }
            if let lastPhoto = era.draft.momentIDs.last.flatMap({ ends[$0] }) {
                times.append(lastPhoto.addingTimeInterval(config.currentTripWindow))
                times.append(lastPhoto.addingTimeInterval(config.longGap))
            }
        }
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return times.filter { $0 > now }.reduce(midnight, min)
    }

    /// What's saved now.
    @concurrent
    static func savedCounts(in container: ModelContainer) async throws -> SavedCounts {
        let context = ModelContext(container)
        return SavedCounts(
            eras: try context.fetchCount(FetchDescriptor<Era>()),
            moments: try context.fetchCount(FetchDescriptor<Moment>())
        )
    }

    /// Whether some saved eras still need their places' names, which takes a
    /// full sync to set up.
    @concurrent
    static func hasUnnamedEras(in container: ModelContainer) async throws -> Bool {
        try ModelContext(container).fetchCount(FetchDescriptor<Era>(predicate: #Predicate { $0.hasUnknownPlaces == true })) > 0
    }

    /// Identifies this build of Caffy, so a new one always syncs in full: its
    /// pipeline may work differently. The files' dates tell apart builds with
    /// the same version number, as in development.
    static let currentBuild: String = {
        let bundle = Bundle.main
        let files = (try? FileManager.default.contentsOfDirectory(
            at: bundle.bundleURL, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let newest = files.compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max()
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let number = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(version) (\(number)) \(newest?.timeIntervalSinceReferenceDate ?? 0)"
    }()
}
