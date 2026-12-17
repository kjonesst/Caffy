import Foundation
import os
import SwiftData

/// What Caffy last saw of one library song: the counts the next read is
/// compared against to find new plays.
@Model
nonisolated final class LibrarySongState {
    /// `LibrarySongSnapshot.key`: the song's `persistentID`.
    @Attribute(.unique) var key: String
    var lastPlayedDate: Date?
    var playCount: Int
    /// The first time Caffy saw this song.
    var firstSeenAt: Date
    /// The last time its counts changed (or it was first seen).
    var updatedAt: Date

    init(key: String, lastPlayedDate: Date?, playCount: Int, firstSeenAt: Date) {
        self.key = key
        self.lastPlayedDate = lastPlayedDate
        self.playCount = playCount
        self.firstSeenAt = firstSeenAt
        updatedAt = firstSeenAt
    }
}

/// One play Caffy worked out by comparing library reads.
@Model
nonisolated final class RecordedPlay {
    /// `song.id`, as its own column so plays can be looked up by song.
    var songID: String
    var song: Song
    var start: Date
    var end: Date
    /// The play happened somewhere between `start` and `end`, not over all
    /// of it. See `ListeningEvent`.
    var isEstimated: Bool
    /// `false` when the window is too long to match to a moment.
    var isMatchable: Bool
    /// A last-played date from before recording began, not a play Caffy saw
    /// happen. See `ListeningEvent.isSeeded`.
    var isSeeded: Bool = false
    var recordedAt: Date

    init(_ event: ListeningEvent, recordedAt: Date) {
        songID = event.song.id
        song = event.song
        start = event.interval.start
        end = event.interval.end
        isEstimated = event.isEstimated
        isMatchable = event.isMatchable
        isSeeded = event.isSeeded
        self.recordedAt = recordedAt
    }

    var event: ListeningEvent {
        ListeningEvent(song: song, interval: DateInterval(start: start, end: max(start, end)), isEstimated: isEstimated, isMatchable: isMatchable, isSeeded: isSeeded)
    }
}

/// One read of the music library by `ListeningRecorder`.
///
/// The latest one says when the library was last looked at, which bounds the
/// window that new plays found by the next read can fall in. The rest only say
/// how recording went, so after `keptFor` they're removed and just counted.
@Model
nonisolated final class ListeningCheck {
    /// How long a check is kept.
    static let keptFor: TimeInterval = 90 * 24 * 60 * 60

    var at: Date
    var songCount: Int
    /// Observed exact plays. Checks saved before seeded plays were told
    /// apart count seeded ones here too.
    var newExactPlays: Int
    var newEstimatedPlays: Int
    /// Last-played dates from before recording (see `ListeningEvent.isSeeded`).
    var newSeededPlays: Int = 0
    /// How many older checks this one counts, because they were removed when
    /// it was saved.
    var removedChecks: Int = 0

    init(at: Date, songCount: Int, newExactPlays: Int, newEstimatedPlays: Int, newSeededPlays: Int = 0) {
        self.at = at
        self.songCount = songCount
        self.newExactPlays = newExactPlays
        self.newEstimatedPlays = newEstimatedPlays
        self.newSeededPlays = newSeededPlays
    }

    /// Removes the checks from before `keptFor` ago, and counts them in
    /// `latest`, which must be in `context` already. Doesn't save.
    static func removeOld(in context: ModelContext, countingIn latest: ListeningCheck) throws {
        let cutoff = latest.at.addingTimeInterval(-keptFor)
        for check in try context.fetch(FetchDescriptor<ListeningCheck>(predicate: #Predicate { $0.at < cutoff })) {
            latest.removedChecks += 1 + check.removedChecks
            context.delete(check)
        }
    }

    /// How many times the library has been read, removed checks included.
    static func totalReads(in context: ModelContext) throws -> Int {
        try context.fetch(FetchDescriptor<ListeningCheck>()).reduce(0) { $0 + 1 + $1.removedChecks }
    }
}

/// Where recorded listening history is kept.
///
/// History can't be rebuilt: it only exists from the day recording started.
/// So it lives in its own store, apart from the eras and moments the pipeline
/// derives (and may one day clear with "Rebuild eras"). Only "Delete all
/// data" should clear it, through `deleteAll(in:)`.
///
/// **Changing these models:** SwiftData must be able to update an existing
/// store by itself, so only add properties that are optional or have a
/// default. Anything more (a new required property, a different type) leaves
/// people with a database that won't open. A `SchemaMigrationPlan` doesn't
/// help: SwiftData runs its custom stage and then refuses the same changes,
/// and once a plan has stages it also refuses stores older than the plan.
/// `SavedDatabaseTests` opens databases saved by past versions to catch this.
nonisolated enum ListeningHistoryStore {
    /// `PublishedPlaylistRecord` and `CatalogArtwork` aren't listening
    /// history, but they live here for the same reason: they must survive a
    /// rebuild of the derived store.
    static let models: [any PersistentModel.Type] = [
        LibrarySongState.self, RecordedPlay.self, ListeningCheck.self, PublishedPlaylistRecord.self, CatalogArtwork.self
    ]

    /// The store's configuration.
    ///
    /// It stays `cloudKitDatabase: .none` for good, even if eras sync through
    /// iCloud one day. iCloud Music Library already syncs play counts between
    /// devices, so two devices recording into one history would count each
    /// play twice, and their estimated windows wouldn't line up closely
    /// enough to remove the copies. Keeping it local is also what makes
    /// `@Attribute(.unique)` safe here (CloudKit doesn't allow it).
    ///
    /// - Parameter folder: where the store goes, for tests. `nil` is the
    ///   app's own place, Application Support.
    static func configuration(inMemory: Bool = false, folder: URL? = nil) -> ModelConfiguration {
        if let folder {
            return ModelConfiguration(
                "ListeningHistory",
                schema: Schema(models),
                url: folder.appending(path: "ListeningHistory.store"),
                cloudKitDatabase: .none
            )
        }
        return ModelConfiguration(
            "ListeningHistory",
            schema: Schema(models),
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: .none
        )
    }

    /// Clears all recorded listening history. For "Delete all data" only.
    static func deleteAll(in context: ModelContext) throws {
        try context.delete(model: RecordedPlay.self)
        try context.delete(model: LibrarySongState.self)
        try context.delete(model: ListeningCheck.self)
        try context.save()
    }

    // MARK: - One-off fixes

    /// The `UserDefaults` key (shared with `@AppStorage`) recording that
    /// `markSeededPlays(in:)` has run.
    static let markSeededPlaysKey = "didMarkSeededPlays"

    /// Plays recorded before seeded plays were told apart were all saved as
    /// observed. This marks the ones that must be seeded, once.
    static func markSeededPlaysOnce(in context: ModelContext, defaults: UserDefaults) throws {
        guard !defaults.bool(forKey: markSeededPlaysKey) else { return }
        try markSeededPlays(in: context)
        defaults.set(true, forKey: markSeededPlaysKey)
    }

    /// Marks every play that ends before recording began as seeded: the
    /// recorder can't have seen a play from before it first read the library.
    /// Recording began at the earliest `LibrarySongState.firstSeenAt`. Running
    /// it again changes nothing. Returns how many plays changed.
    @discardableResult
    static func markSeededPlays(in context: ModelContext) throws -> Int {
        var first = FetchDescriptor<LibrarySongState>(sortBy: [SortDescriptor(\.firstSeenAt)])
        first.fetchLimit = 1
        guard let recordingStart = try context.fetch(first).first?.firstSeenAt else { return 0 }
        let plays = try context.fetch(FetchDescriptor<RecordedPlay>(
            predicate: #Predicate { $0.end < recordingStart && !$0.isSeeded }
        ))
        for play in plays {
            play.isSeeded = true
        }
        if !plays.isEmpty { try context.save() }
        return plays.count
    }
}

/// Caffy's database: the derived store (eras, moments, places, playlists) and
/// the listening history store, in one container.
nonisolated enum CaffyStore {
    /// Everything the era pipeline derives. Safe to clear and rebuild.
    static let derivedModels: [any PersistentModel.Type] = [Era.self, Moment.self, Place.self, CaffyPlaylist.self]

    /// Why the database didn't open, in the device console (filter by
    /// "database").
    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "database")

    /// - Parameter folder: where the stores go, for tests. `nil` is the app's
    ///   own place, Application Support.
    static func makeContainer(inMemory: Bool = false, folder: URL? = nil) throws -> ModelContainer {
        try ModelContainer(
            for: Schema(derivedModels + ListeningHistoryStore.models),
            configurations: derivedConfiguration(inMemory: inMemory, folder: folder),
            ListeningHistoryStore.configuration(inMemory: inMemory, folder: folder)
        )
    }

    /// No name, so the derived store keeps the file it had before listening
    /// history had a store of its own.
    ///
    /// `cloudKitDatabase: .none` because Caffy has an iCloud container (for
    /// the history backup, `HistoryBackupStore`): without it SwiftData would
    /// try to sync this store through CloudKit, which its models don't allow,
    /// and the store wouldn't open.
    static func derivedConfiguration(inMemory: Bool = false, folder: URL? = nil) -> ModelConfiguration {
        if let folder {
            return ModelConfiguration(
                schema: Schema(derivedModels), url: folder.appending(path: "default.store"), cloudKitDatabase: .none
            )
        }
        return ModelConfiguration(schema: Schema(derivedModels), isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
    }

    // MARK: - Opening, and recovering

    /// Opens the database for the app, recovering if it can.
    ///
    /// If the container won't open (for example after a model change that
    /// SwiftData can't migrate on its own), this first finds out which store
    /// is at fault:
    ///
    /// - **Listening history:** it can't be rebuilt, so nothing is moved or
    ///   deleted. This returns the error, and the app says so instead of
    ///   crashing on every launch.
    /// - **The derived store:** it's moved aside and the container is opened
    ///   again with a fresh one. Eras are rebuilt from the photo library on
    ///   the next sync. If that doesn't open either (a full disk, say), the
    ///   old store goes back where it was and this returns the error.
    ///
    /// A store that can't be read because the iPhone is locked isn't at fault,
    /// so nothing is moved and this returns `Locked`.
    static func openForApp(folder: URL? = nil, fileManager: FileManager = .default) -> Result<ModelContainer, Error> {
        // Asked first, so a locked store is never even tried.
        guard !isLocked(folder: folder) else { return .failure(Locked()) }
        do {
            let container = try makeContainer(folder: folder)
            allowHistoryWhileLocked(folder: folder, fileManager: fileManager)
            return .success(container)
        } catch {
            logger.error("The database didn't open: \(String(describing: error), privacy: .public)")
        }
        // It may have been locked in the meantime.
        guard !isLocked(folder: folder) else { return .failure(Locked()) }

        do {
            _ = try ModelContainer(
                for: Schema(ListeningHistoryStore.models),
                configurations: ListeningHistoryStore.configuration(folder: folder)
            )
        } catch {
            logger.error("The listening history store is at fault, so nothing was moved")
            return .failure(error)
        }

        let store = derivedConfiguration(folder: folder).url
        do {
            let aside = try moveAside(store, fileManager: fileManager)
            do {
                let container = try makeContainer(folder: folder)
                allowHistoryWhileLocked(folder: folder, fileManager: fileManager)
                logger.notice("The era store was set aside and will be rebuilt")
                removeCopies(of: store, except: aside, fileManager: fileManager)
                return .success(container)
            } catch {
                try putBack(aside, to: store, fileManager: fileManager)
                throw error
            }
        } catch {
            logger.error("The era store couldn't be replaced: \(String(describing: error), privacy: .public)")
            return .failure(error)
        }
    }

    // MARK: - While the iPhone is locked

    /// The database can't be read now because the iPhone is locked (see
    /// Caffy.entitlements). It's fine, and opens once it's unlocked.
    struct Locked: Error {}

    /// Whether any of the database's files is there but may not be read, which
    /// is how iOS treats protected files while the iPhone is locked.
    private static func isLocked(folder: URL?) -> Bool {
        let stores = [derivedConfiguration(folder: folder).url, ListeningHistoryStore.configuration(folder: folder).url]
        return stores.contains { store in
            storeFileSuffixes.contains { suffix in
                let descriptor = open(file(store, suffix).path, O_RDONLY)
                guard descriptor < 0 else {
                    close(descriptor)
                    return false
                }
                return errno == EPERM || errno == EACCES
            }
        }
    }

    /// Opens only the listening history, for recording plays while the rest
    /// of the database is locked.
    static func openHistoryOnly(folder: URL? = nil) throws -> ModelContainer {
        let container = try ModelContainer(
            for: Schema(ListeningHistoryStore.models),
            configurations: ListeningHistoryStore.configuration(folder: folder)
        )
        allowHistoryWhileLocked(folder: folder)
        return container
    }

    /// Lets the listening history be opened while the iPhone is locked, once
    /// it's been unlocked since it was last restarted. Everything else keeps
    /// the stricter protection in Caffy.entitlements.
    ///
    /// Done each time it's opened, because SQLite may have made its side files
    /// anew. If it doesn't work, plays just aren't recorded while locked.
    private static func allowHistoryWhileLocked(folder: URL?, fileManager: FileManager = .default) {
        let store = ListeningHistoryStore.configuration(folder: folder).url
        for suffix in storeFileSuffixes where fileManager.fileExists(atPath: file(store, suffix).path) {
            do {
                try fileManager.setAttributes(
                    [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file(store, suffix).path
                )
            } catch {
                logger.error("The history's protection wasn't changed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// A SQLite store is up to three files: the store and its side files.
    private static let storeFileSuffixes = ["", "-wal", "-shm"]
    private static let asideMarker = ".unreadable-"

    private static func file(_ store: URL, _ suffix: String) -> URL {
        URL(fileURLWithPath: store.path + suffix)
    }

    /// Renames a SQLite store and its side files with a timestamp, rather
    /// than deleting them, so nothing is lost for good. Returns the store's
    /// new place.
    @discardableResult
    static func moveAside(_ storeURL: URL, fileManager: FileManager = .default, now: Date = .now) throws -> URL {
        let aside = file(storeURL, asideMarker + String(Int(now.timeIntervalSince1970)))
        for suffix in storeFileSuffixes where fileManager.fileExists(atPath: file(storeURL, suffix).path) {
            try fileManager.moveItem(at: file(storeURL, suffix), to: file(aside, suffix))
        }
        return aside
    }

    /// Undoes `moveAside`, replacing whatever was made at `storeURL` since.
    /// Does nothing when there was no store to move.
    static func putBack(_ aside: URL, to storeURL: URL, fileManager: FileManager = .default) throws {
        guard fileManager.fileExists(atPath: aside.path) else { return }
        for suffix in storeFileSuffixes {
            let current = file(storeURL, suffix)
            if fileManager.fileExists(atPath: current.path) {
                try fileManager.removeItem(at: current)
            }
            if fileManager.fileExists(atPath: file(aside, suffix).path) {
                try fileManager.moveItem(at: file(aside, suffix), to: current)
            }
        }
    }

    /// Deletes copies that earlier recoveries set aside, so they don't pile
    /// up (they hold photo places). Only the latest one, `kept`, stays.
    static func removeCopies(of storeURL: URL, except kept: URL, fileManager: FileManager = .default) {
        let folder = storeURL.deletingLastPathComponent()
        let names = (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(storeURL.lastPathComponent + asideMarker) && !name.hasPrefix(kept.lastPathComponent) {
            try? fileManager.removeItem(at: folder.appending(path: name))
        }
    }
}
