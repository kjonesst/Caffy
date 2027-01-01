import Foundation
import Observation
import os
import Photos
import SwiftData

/// How a sync went.
enum LibrarySyncOutcome: Equatable {
    /// The database now matches the library.
    case synced(eras: Int, moments: Int)
    /// Caffy may not read the photo library, so nothing changed.
    case noAccess
    /// Another sync was running; it will run again once it finishes.
    case queued
    /// Reading the listening history or saving failed; the database is as it
    /// was before.
    case failed(String)

    var isSynced: Bool {
        if case .synced = self { true } else { false }
    }
}

/// Keeps the saved eras in step with the user's photo library.
///
/// One sync: read every photo → group into moments → record new listening
/// (reading the music library once) → fetch listening → run the era pipeline
/// (with saved frozen eras and the library) → save. Nearly all of it, reading
/// the database included, runs off the main actor; only what's different is
/// written here, on it (see `EraChanges`).
///
/// A sync whose input is the same as last time's stops before the pipeline
/// (see `SyncRecord`).
///
/// Place names and cover art need the network, so they're looked up after the
/// eras are saved, and filled in as they arrive.
///
/// A sync asked for while one is running isn't lost: the running one goes
/// round again when it finishes, so the database always ends up matching the
/// latest library.
@MainActor
@Observable
final class LibrarySync {
    /// Whether the last sync failed, so the eras on screen may be out of
    /// date. Home shows a notice until a sync works again.
    private(set) var lastSyncFailed = false

    /// Why a sync failed, in the device console (filter by "sync"). Home only
    /// says that the eras couldn't be updated.
    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "sync")

    private let context: ModelContext
    private let reader: any PhotoLibraryReader
    private let listening: any ListeningSource
    private let recorder: ListeningRecorder?
    private let pipeline: EraPipeline
    private let calendar: Calendar
    private let now: () -> Date
    private let defaults: UserDefaults
    /// Re-links era playlists to their published Apple Music playlists after
    /// each save (see `PlaylistLedger`). Needs a container with the listening
    /// history store, so only the app's own sync turns it on.
    private let relinksPlaylists: Bool
    /// Where cover art comes from (see `ArtworkFiller`). `nil` leaves songs
    /// without art. Needs a container with the listening history store.
    private let artworkLookup: (any CatalogSongLookup)?

    /// Whether a sync may stop early when nothing has changed since the last
    /// one, even in an earlier launch. Only the app's own sync does.
    private let skipsUnchanged: Bool
    /// How long after the last photo change a sync starts.
    private let changeDelay: Duration
    /// Identifies this build of the app, for `SyncRecord`.
    private let build: String

    /// The next sync runs in full whatever its input looks like: a photo's
    /// picture changed, which can change colours but isn't in the input.
    @ObservationIgnored private var mustSyncInFull = false
    /// How many syncs stopped early. For tests.
    @ObservationIgnored private(set) var skippedSyncs = 0
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var runAgain = false
    @ObservationIgnored private var isObservingChanges = false
    @ObservationIgnored private var changeRelay: PhotoLibraryChangeRelay?
    @ObservationIgnored private var pendingChange: Task<Void, Never>?
    /// The pass `recordListening()` just made, so the sync it usually leads
    /// to can use that library read instead of making a second one (reading
    /// a large music library is the slowest part of recording).
    @ObservationIgnored private var freshPass: (pass: RecordPass, at: Date)?
    /// Cover art being looked up after the last sync (see `sync()`).
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    /// Eras saved without all their places' names, oldest first (see `nameEras()`).
    @ObservationIgnored private var unnamedEras: [UnnamedEra] = []
    /// What the saved titles were written from.
    @ObservationIgnored private var eraTitles = EraTitles()
    /// The places being looked up for `unnamedEras`.
    @ObservationIgnored private var namingTask: Task<Void, Never>?
    /// How old a `freshPass` may be and still stand in for a new read.
    private static let freshPassLifetime: TimeInterval = 30
    /// When the music library was last read, if Caffy may read it.
    @ObservationIgnored private var lastLibraryRead: Date?
    /// The shortest time between two reads by `catchUp()`. A song takes
    /// longer than this to play, so a sooner read would rarely find anything,
    /// and the next one finds it anyway.
    private static let minimumReadInterval: TimeInterval = 60
    /// When the photos the saved eras come from were read. Notifications need
    /// it to tell a trip that has ended from one Caffy hasn't looked at lately.
    @ObservationIgnored private(set) var lastPhotoRead: Date?
    /// Changes whenever this sync may have changed the saved eras, so a reader
    /// can tell whether what it worked out from them still stands.
    @ObservationIgnored private(set) var erasVersion = UUID()
    /// `catchUp()` reads the photos again after this long, even with no new
    /// plays. While Caffy is open, `observeLibraryChanges()` keeps up.
    private static let photoReadLifetime: TimeInterval = 6 * 60 * 60

    init(
        context: ModelContext,
        reader: any PhotoLibraryReader,
        listening: any ListeningSource,
        recorder: ListeningRecorder? = nil,
        pipeline: EraPipeline,
        calendar: Calendar = .current,
        now: @escaping () -> Date = { .now },
        defaults: UserDefaults = .standard,
        relinksPlaylists: Bool = false,
        artworkLookup: (any CatalogSongLookup)? = nil,
        skipsUnchanged: Bool = false,
        build: String = SyncRecord.currentBuild,
        changeDelay: Duration = .seconds(2)
    ) {
        self.changeDelay = changeDelay
        self.skipsUnchanged = skipsUnchanged
        self.build = build
        self.relinksPlaylists = relinksPlaylists
        self.artworkLookup = artworkLookup
        self.context = context
        self.reader = reader
        self.listening = listening
        self.recorder = recorder
        self.pipeline = pipeline
        self.calendar = calendar
        self.now = now
        self.defaults = defaults
    }

    /// The app's sync: the real photo library, Apple's place names, photo
    /// colours from thumbnails, the listening history Caffy records from
    /// the music library (none without Apple Music access), and cover art
    /// from the Apple Music catalog.
    ///
    /// - Parameter recorder: the app's shared one (see `AppDatabase`). `nil`
    ///   makes its own.
    static func live(context: ModelContext, recorder: ListeningRecorder? = nil) -> LibrarySync {
        LibrarySync(
            context: context,
            reader: PhotoKitLibraryReader(),
            listening: RecordedListeningSource(container: context.container),
            recorder: recorder ?? ListeningRecorder(modelContainer: context.container, reader: MediaPlayerLibraryReader()),
            pipeline: EraPipeline(
                namer: MapKitPlaceLookup.cachedNamer(), sampler: PhotoKitColorSampler(),
                dayNamer: MapKitPlaceLookup.cachedNamer(cacheFile: PlaceNameCache.dayFileURL),
                classifier: VisionSceneClassifier()
            ),
            relinksPlaylists: true,
            artworkLookup: LiveCatalogSongLookup(),
            skipsUnchanged: true
        )
    }

    private var artwork: ArtworkFiller? {
        artworkLookup.map { ArtworkFiller(context: context, resolver: ArtworkResolver(lookup: $0)) }
    }

    private var container: ModelContainer { context.container }

    /// Syncs now, or, if a sync is running, makes it go round once more.
    @discardableResult
    func sync() async -> LibrarySyncOutcome {
        guard !isRunning else {
            runAgain = true
            return .queued
        }
        isRunning = true
        defer { isRunning = false }

        var outcome: LibrarySyncOutcome
        repeat {
            runAgain = false
            outcome = await syncOnce()
        } while runAgain

        if case .failed = outcome {
            lastSyncFailed = true
        } else if lastSyncFailed {
            lastSyncFailed = false
        }
        // Art is decoration, and a first sync can need dozens of catalog
        // requests, so it's looked up after the eras are saved and this
        // returns, rather than holding up the sync. A sync that failed may have
        // interrupted the last lookup, so it carries on then too.
        if outcome != .noAccess, !isArtworkUpToDate {
            fillArtworkLater()
        }
        startNamingEras()
        return outcome
    }

    /// Whether the saved songs were checked for missing art since they last
    /// changed, and none is due another try. Checking reads every moment.
    private var isArtworkUpToDate: Bool {
        guard skipsUnchanged, let due = SyncRecord.load(from: defaults)?.artworkCheckDue else { return false }
        return now() < due
    }

    /// Waits for cover art the last sync started looking up. For tests.
    func artworkFilled() async {
        await artworkTask?.value
    }

    /// Does nothing when a lookup is still running, which it is only after a
    /// sync that stopped early: one that saves has interrupted it.
    private func fillArtworkLater() {
        guard artworkLookup != nil, artworkTask == nil else { return }
        let started = now()
        artworkTask = Task {
            await fillArtwork(now: started)
            // A sync that cancelled this has already cleared it.
            if !Task.isCancelled { artworkTask = nil }
        }
    }

    /// Tries again to name eras whose places couldn't be looked up, say
    /// because the iPhone was offline. Does nothing when there are none, or
    /// when a sync or a lookup is running (a sync does this itself).
    func retryNamingEras() {
        guard !isRunning, namingTask == nil else { return }
        startNamingEras()
    }

    /// Whether the last sync's place lookups are still running.
    var isNamingEras: Bool { namingTask != nil }

    /// Waits for the place lookups the last sync started.
    func erasNamed() async {
        await namingTask?.value
    }

    private func startNamingEras() {
        guard !unnamedEras.isEmpty else { return }
        namingTask = Task {
            await nameEras()
            // A sync that cancelled this has already cleared it.
            if !Task.isCancelled { namingTask = nil }
        }
    }

    /// Looks up the places of every era in `unnamedEras`, newest era first (as
    /// Home shows them), and gives each era its title as soon as its own
    /// places are done. Eras with a place that couldn't be looked up stay in
    /// the list, for `retryNamingEras()` or the next sync.
    private func nameEras() async {
        let store = EraStore(context: context)
        let narrator = TemplateNarrator(calendar: calendar, now: now(), config: pipeline.config)
        var results: [Coordinate: PlaceLookupResult] = [:]
        // Looked up apart from the rest, so they're remembered apart too.
        var shownResults: [Coordinate: PlaceLookupResult] = [:]
        for era in unnamedEras.reversed() {
            for place in era.lookups where results[place] == nil {
                let result = await pipeline.namer.lookUp(place)
                // A sync has started, and works from the titles as they are.
                // It starts this again; the names found so far are remembered.
                guard !Task.isCancelled else { return }
                results[place] = result
            }
            for place in era.shown where shownResults[place] == nil {
                let result = await pipeline.placeNamerForDays.lookUp(place)
                guard !Task.isCancelled else { return }
                shownResults[place] = result
            }
            let hasUnknownPlaces = era.hasUnknownPlaces(in: results, shownResults: shownResults)
            var titles = eraTitles
            era.name(in: &titles, from: results, shownResults: shownResults, narrator: narrator)
            let before = eraTitles.unique(narrator: narrator)
            let changed = titles.unique(narrator: narrator).filter { before[$0.key] != $0.value }
            // Even with no title changed: the places now have names.
            defer { erasVersion = UUID() }
            do {
                try store.rename(changed, named: era.id, hasUnknownPlaces: hasUnknownPlaces)
                eraTitles = titles
            } catch {
                context.rollback()
                Self.logger.error("Naming an era failed: \(String(describing: error), privacy: .public)")
                continue
            }
            if !hasUnknownPlaces {
                unnamedEras.removeAll { $0.id == era.id }
            }
        }
    }

    /// Catches up when the user comes back to the app: records what they
    /// played while away, and syncs if there's anything new, recorded now or in
    /// the background, if the last sync failed, or if the photos haven't been
    /// read for a while. Each read of the music library narrows down when
    /// those plays happened, so this reads it on every return, unless it just
    /// has.
    func catchUp() async {
        let sinceRead = lastLibraryRead.map { now().timeIntervalSince($0) }
        // A negative time means the clock was set back, so that says nothing.
        let hasJustRead = sinceRead.map { (0..<Self.minimumReadInterval).contains($0) } ?? false
        if !hasJustRead { await recordListening() }
        let newPlays = await recorder?.unsyncedPlays ?? 0
        let arePhotosStale = lastPhotoRead.map { now().timeIntervalSince($0) >= Self.photoReadLifetime } ?? false
        guard newPlays > 0 || lastSyncFailed || arePhotosStale else {
            // Eras made offline may be missing their places.
            retryNamingEras()
            return
        }
        await sync()
    }

    /// Records any new plays from the music library, without syncing.
    /// Returns `nil` without a recorder or music access.
    @discardableResult
    func recordListening() async -> RecordSummary? {
        guard let recorder else { return nil }
        let at = now()
        let pass = await recorder.pass(now: at)
        freshPass = (pass, at)
        if pass.library != nil { lastLibraryRead = at }
        return pass.summary
    }

    /// The music library for a sync at `now`: the one `recordListening()`
    /// read moments ago if there is one, or a new recording pass.
    private func libraryForSync(now: Date) async -> [LibrarySongSnapshot] {
        if let fresh = freshPass {
            freshPass = nil
            if now.timeIntervalSince(fresh.at) < Self.freshPassLifetime, let library = fresh.pass.library {
                return library
            }
        }
        guard let library = await recorder?.pass(now: now).library else { return [] }
        lastLibraryRead = now
        return library
    }

    private func syncOnce() async -> LibrarySyncOutcome {
        // So no title changes between reading the saved eras and saving them.
        namingTask?.cancel()
        namingTask = nil
        // This reads the photos as they are now, so it covers any change still
        // waiting for a sync of its own. One that comes later asks again.
        pendingChange?.cancel()
        pendingChange = nil
        let isInFull = mustSyncInFull
        mustSyncInFull = false
        let outcome = await syncOnce(inFull: isInFull)
        if isInFull, !outcome.isSynced { mustSyncInFull = true }
        return outcome
    }

    /// - Parameter isInFull: don't stop early, even if nothing seems to have
    ///   changed.
    private func syncOnce(inFull isInFull: Bool) async -> LibrarySyncOutcome {
        let photosReadAt = self.now()
        guard let photos = await reader.photos() else { return .noAccess }
        let moments = await Self.group(photos)
        let now = now()
        // Before reading plays, so this sync sees everything played so far.
        // The library it reads also gives the eras' library additions.
        let library = await libraryForSync(now: now)
        // Counted before the plays are read, so one recorded in between waits
        // for the next sync rather than being missed.
        let newPlays = await recorder?.unsyncedPlays ?? 0

        do {
            // Taken before the plays are read, so one recorded in between
            // makes the next sync run in full.
            let inputs = skipsUnchanged
                ? await SyncRecord.hash(
                    moments: moments, playsFingerprint: try await listening.fingerprint(), library: library,
                    calendar: calendar, build: build
                )
                : nil
            if !isInFull, let inputs, let saved = try await unchangedSince(inputs, now: now) {
                skippedSyncs += 1
                await recorder?.markSynced(newPlays)
                lastPhotoRead = photosReadAt
                return .synced(eras: saved.eras, moments: moments.count)
            }

            // If the history can't be read, the sync fails. Carrying on as if
            // nothing had been played would take the songs out of the eras,
            // and an era that froze in this sync would never get them back.
            var plays: [ListeningEvent] = []
            if let first = moments.first {
                // A day before the first photo, so its moment can match songs.
                let span = DateInterval(start: first.start.addingTimeInterval(-24 * 60 * 60), end: max(now, first.start))
                plays = try await listening.plays(in: span)
            }

            // So the two never write the same songs at once. A cancelled lookup
            // writes nothing more, so there's no need to wait for it, and the
            // art it has found so far is cached. It carries on after this sync.
            artworkTask?.cancel()
            artworkTask = nil

            try EraStore(context: context).resetEmptyFrozenMomentSongsOnce(defaults: defaults)
            let frozen = try await Self.frozenEras(in: container)
            let retitlesFrozen = !defaults.bool(forKey: EraStore.retitledFrozenErasKey)
            let retitlesFrozenDays = !defaults.bool(forKey: EraStore.retitledFrozenDaysKey)
            let retitlesFrozenSeasons = !defaults.bool(forKey: EraStore.retitledFrozenSeasonsKey)
            let retitlesFrozenDated = !defaults.bool(forKey: EraStore.retitledFrozenDatedKey)
            var result = await pipeline.run(
                moments: moments, plays: plays, library: library, frozen: frozen,
                retitlesFrozen: retitlesFrozen, retitlesFrozenDays: retitlesFrozenDays,
                retitlesFrozenSeasons: retitlesFrozenSeasons, retitlesFrozenDated: retitlesFrozenDated,
                now: now, calendar: calendar
            )
            if artworkLookup != nil {
                result = await Self.apply(try ArtworkFiller.cachedURLs(in: container), to: result)
            }
            // The old record no longer describes the database from here on.
            if skipsUnchanged { SyncRecord.clear(in: defaults) }
            try await save(result, moments: moments, now: now)
            unnamedEras = result.unnamed
            eraTitles = result.titles
            if retitlesFrozen { defaults.set(true, forKey: EraStore.retitledFrozenErasKey) }
            if retitlesFrozenDays { defaults.set(true, forKey: EraStore.retitledFrozenDaysKey) }
            if retitlesFrozenSeasons { defaults.set(true, forKey: EraStore.retitledFrozenSeasonsKey) }
            if retitlesFrozenDated { defaults.set(true, forKey: EraStore.retitledFrozenDatedKey) }
            if relinksPlaylists {
                try PlaylistLedger(context: context).relinkPlaylists()
            }
            if let inputs {
                let validUntil = SyncRecord.validUntil(
                    eras: result.eras, moments: moments, now: now, calendar: calendar, config: pipeline.config
                )
                SyncRecord(
                    inputs: inputs, savedAt: now, validUntil: validUntil, saved: try await SyncRecord.savedCounts(in: container)
                ).save(to: defaults)
            }
            await recorder?.markSynced(newPlays)
            lastPhotoRead = photosReadAt
            return .synced(eras: result.eras.count, moments: moments.count)
        } catch {
            context.rollback()
            Self.logger.error("Sync failed: \(String(describing: error), privacy: .public)")
            return .failed(error.localizedDescription)
        }
    }

    /// What's saved, if the last full sync had these same `inputs` and the
    /// database still holds what it saved. `nil` means a full sync is needed.
    private func unchangedSince(_ inputs: UInt64, now: Date) async throws -> SyncRecord.SavedCounts? {
        guard let record = SyncRecord.load(from: defaults), record.covers(inputs: inputs, now: now),
              try await SyncRecord.savedCounts(in: container) == record.saved,
              try await !SyncRecord.hasUnnamedEras(in: container)
        else { return nil }
        return record.saved
    }

    /// Saves what `result` changes, having compared it off the main actor.
    private func save(_ result: EraPipelineResult, moments: [PhotoMoment], now: Date) async throws {
        // Even if it fails, which could be partway through.
        defer { erasVersion = UUID() }
        let changes = try await EraChanges.prepare(result, moments: moments, now: now, container: container)
        do {
            try changes.apply(to: context)
        } catch EraChanges.ApplyError.missingObjects {
            // The database changed in between, so compare again, here.
            context.rollback()
            try EraStore(context: context).save(result, moments: moments, now: now)
        }
    }

    @concurrent
    private static func frozenEras(in container: ModelContainer) async throws -> [FrozenEra] {
        try EraStore(context: ModelContext(container)).frozenEras()
    }

    @concurrent
    private static func apply(_ urls: [String: URL], to result: EraPipelineResult) async -> EraPipelineResult {
        ArtworkResolver.apply(urls, to: result)
    }

    /// Looks up missing cover art once the eras are saved. Art is only
    /// decoration, so a failure (offline, no Apple Music access) doesn't fail
    /// the sync; the next one looks up what's still missing.
    private func fillArtwork(now: Date) async {
        guard let artwork else { return }
        do {
            let check = try await artwork.fill(now: now)
            // Still about the songs as the last full sync saved them: a new
            // one cancels this before it changes any.
            guard !Task.isCancelled, skipsUnchanged, var record = SyncRecord.load(from: defaults) else { return }
            record.artworkCheckDue = check.nextCheck
            record.save(to: defaults)
        } catch {
            context.rollback()
            guard !Task.isCancelled else { return }
            Self.logger.info("Cover art wasn't filled in: \(String(describing: error), privacy: .public)")
        }
    }

    /// Grouping a large library takes a moment, so it happens off the main actor.
    @concurrent
    private static func group(_ photos: [PhotoItem]) async -> [PhotoMoment] {
        MomentGrouper.group(photos)
    }

    // MARK: - Library changes

    /// Syncs again whenever the photo library changes while Caffy is open,
    /// two seconds after the last change (so an import of many photos means
    /// one sync, not hundreds). Changes that can't affect eras, such as
    /// favouriting a photo or editing an album, are ignored. Only call this
    /// once photo access is granted.
    func observeLibraryChanges() async {
        guard !isObservingChanges else { return }
        isObservingChanges = true
        changeRelay = await PhotoLibraryChangeRelay.register { [weak self] pictureChanged in
            // Unwrapped once here, so the task below captures a constant.
            guard let self else { return }
            Task { @MainActor in self.photosChanged(pictureChanged: pictureChanged) }
        }
    }

    /// Syncs in a moment, unless a sync that starts before then reads the
    /// photos first: coming back to Caffy after taking some often starts one.
    ///
    /// - Parameter pictureChanged: a photo may look different, rather than
    ///   photos only coming, going or moving.
    func photosChanged(pictureChanged: Bool) {
        if pictureChanged { mustSyncInFull = true }
        pendingChange?.cancel()
        pendingChange = Task {
            try? await Task.sleep(for: changeDelay)
            guard !Task.isCancelled else { return }
            // Cleared first, or the sync would cancel the task it runs in.
            pendingChange = nil
            await sync()
        }
    }

    /// Waits for the sync the last photo change asked for, if it's still to
    /// come. For tests.
    func changesSynced() async {
        await pendingChange?.value
    }
}

/// Passes on PhotoKit's change notifications (which arrive on a background
/// queue) to a closure, but only those that could change what
/// `PhotoKitLibraryReader` reads, or a photo's colours. The closure is told
/// whether a photo's picture may have changed.
///
/// PhotoKit reports every change to the library: favourites, albums,
/// videos. Each one would otherwise mean a full sync.
private nonisolated final class PhotoLibraryChangeRelay: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let onChange: @Sendable (_ pictureChanged: Bool) -> Void
    private let lock = NSLock()
    /// Every image as of the last change, for PhotoKit to compare against.
    /// Guarded by `lock`.
    private var images: PHFetchResult<PHAsset>

    private init(images: PHFetchResult<PHAsset>, onChange: @escaping @Sendable (_ pictureChanged: Bool) -> Void) {
        self.images = images
        self.onChange = onChange
    }

    /// Makes a relay and registers it with PhotoKit. Off the main actor,
    /// because fetching a large library takes a moment.
    @concurrent
    static func register(onChange: @escaping @Sendable (_ pictureChanged: Bool) -> Void) async -> PhotoLibraryChangeRelay {
        let relay = PhotoLibraryChangeRelay(images: PhotoKitLibraryReader.fetchImages(), onChange: onChange)
        PHPhotoLibrary.shared().register(relay)
        return relay
    }

    func photoLibraryDidChange(_ change: PHChange) {
        let effect = lock.withLock { () -> Effect in
            guard let details = change.changeDetails(for: images) else { return .none }
            images = details.fetchResultAfterChanges
            return Self.effect(of: details, in: change)
        }
        switch effect {
        case .none: break
        case .facts: onChange(false)
        case .picture: onChange(true)
        }
    }

    private enum Effect {
        /// Nothing Caffy notices.
        case none
        /// Photos came or went, or one's date, place, shape or
        /// screenshot-ness changed (`PhotoItem`).
        case facts
        /// A photo's picture changed (an edit can change the era's colours).
        case picture
    }

    private static func effect(of details: PHFetchResultChangeDetails<PHAsset>, in change: PHChange) -> Effect {
        // Too many changes to list (a big import): assume the worst.
        guard details.hasIncrementalChanges else { return .picture }
        var effect = details.insertedObjects.isEmpty && details.removedObjects.isEmpty ? Effect.none : .facts
        for asset in details.changedObjects {
            guard let assetDetails = change.changeDetails(for: asset),
                  let after = assetDetails.objectAfterChanges,
                  !assetDetails.assetContentChanged
            else { return .picture }
            if PhotoItem(asset: assetDetails.objectBeforeChanges) != PhotoItem(asset: after) {
                effect = .facts
            }
        }
        return effect
    }
}
