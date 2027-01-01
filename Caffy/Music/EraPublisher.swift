import Foundation
import Observation
import os
import SwiftData

/// Publishes an era's playlist to Apple Music when its pill is tapped.
///
/// One tap does everything: works out which of the era's songs are in the
/// catalog (mostly from the artwork cache, see `CachedCatalogLookup`), then
/// creates the playlist, or brings an existing one up to date, and returns
/// the link to open. Each tap checks the playlist is still in the library;
/// one the user deleted in Apple Music is made again, because the tap says
/// they want it. Nothing is published without a tap.
///
/// Created once by `ContentView` and shared through the environment, so every
/// card sees the same publishing state.
@MainActor @Observable
final class EraPublisher {
    enum State: Equatable {
        case idle
        /// Tapped on an era that already has a playlist: Caffy is checking
        /// whether it needs writing, and shows no progress unless it does.
        case checking(since: Date)
        /// Making or updating the playlist, one step at a time.
        case publishing(PublishProgress)
        case failed(Failure)

        /// A tap is being handled, so another is ignored.
        var isBusy: Bool {
            switch self {
            case .checking, .publishing: true
            case .idle, .failed: false
            }
        }
    }

    /// Where a publish is, for the listen button's progress bar.
    struct PublishProgress: Equatable {
        var step: PublishStep
        /// When the step started, so the bar can creep and notice a stall.
        var since: Date
        /// Updating a playlist that exists, rather than making one.
        var isUpdate: Bool
    }

    enum Failure: Equatable {
        /// Apple Music isn't authorized.
        case musicAccess(MusicAccess)
        /// No subscription, or Sync Library is off, so playlists can't be added.
        case libraryAccess(MusicLibraryAccess)
        /// None of the era's songs are in the Apple Music catalog.
        case nothingPublishable
        /// Apple Music couldn't be reached, or the write failed.
        case couldNotReach
    }

    struct ListenResult: Equatable {
        let url: URL
        /// The playlist was just made, so the cover guide may be shown.
        let isFirstPublish: Bool
        /// The photo for the playlist's cover: the one in the cover album,
        /// or else the era's highlight. `nil` when the era has no photo.
        var coverPhotoID: String? = nil
        /// The cover photo is in the "Caffinated" album, so the guide can
        /// send the user there.
        var coverIsInAlbum = false
        /// The playlist was made or changed, rather than opened as it was.
        var didWrite = false
    }

    private(set) var states: [String: State] = [:]
    /// How many songs the user added to each era's playlist in Apple Music
    /// that the listen button hasn't announced yet, by era id.
    private(set) var newAdditionCounts: [String: Int] = [:]

    #if DEBUG
    /// Every step each era's last publish went through, for tests.
    @ObservationIgnored private(set) var stepsTaken: [String: [PublishStep]] = [:]
    #endif

    #if DEBUG
    /// What really went wrong in each era's last failed publish, shown under
    /// its listen button in debug builds (the button itself only says
    /// "Couldn't reach Apple Music").
    private(set) var failureDetails: [String: String] = [:]
    #endif

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let publisher: any PlaylistPublishing
    @ObservationIgnored private let lookup: any CatalogSongLookup
    @ObservationIgnored private let album: (any CoverAlbum)?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var isRefreshingAdditions = false
    @ObservationIgnored private var refreshAdditionsAgain = false
    /// When the published playlists were last read for songs added to them.
    @ObservationIgnored private var lastAdditionsRead: Date?
    @ObservationIgnored private var isWaitingToRefresh = false
    /// The shortest time between two reads on coming back to Caffy.
    @ObservationIgnored private let minimumRefreshInterval: TimeInterval

    /// Why a publish failed, in the device console (filter by "publish").
    /// The listen button only says "Couldn't reach Apple Music" for every
    /// failure, so this is where the real cause shows.
    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "publish")

    init(
        context: ModelContext,
        publisher: any PlaylistPublishing,
        lookup: any CatalogSongLookup,
        album: (any CoverAlbum)? = nil,
        now: @escaping () -> Date = { .now },
        minimumRefreshInterval: TimeInterval = 60
    ) {
        self.minimumRefreshInterval = minimumRefreshInterval
        self.context = context
        self.publisher = publisher
        self.lookup = lookup
        self.album = album
        self.now = now
    }

    /// The app's publisher: MusicKit for the catalog and the library, and
    /// PhotoKit for the cover album.
    static func live(context: ModelContext) -> EraPublisher {
        EraPublisher(
            context: context, publisher: LivePlaylistPublisher(), lookup: LiveCatalogSongLookup(), album: PhotoKitCoverAlbum()
        )
    }

    func state(for era: Era) -> State {
        era.eraID.flatMap { states[$0] } ?? .idle
    }

    /// Songs the user added to the era's playlist in Apple Music that the
    /// listen button hasn't announced yet. Cleared by `markAdditionsSeen`.
    func newAdditions(for era: Era) -> Int {
        era.eraID.flatMap { newAdditionCounts[$0] } ?? 0
    }

    /// Records the era's added songs as announced, once its playlist has been
    /// opened from the listen button. Songs added later are announced again.
    func markAdditionsSeen(for era: Era) {
        guard let eraID = era.eraID, newAdditions(for: era) > 0 else { return }
        let keys = (era.playlist?.addedInAppleMusic ?? []).map(\.publishedTrackKey)
        try? PlaylistLedger(context: context).setAnnouncedAdditionKeys(keys, forEraID: eraID)
        setNewAdditions(0, forEraID: eraID)
    }

    /// Changes an era's count only when it's different. Any write to the
    /// dictionary, even of the same value, redraws every era's listen
    /// button, and a refresh goes through every published playlist.
    private func setNewAdditions(_ count: Int, forEraID eraID: String) {
        guard newAdditionCounts[eraID] ?? 0 != count else { return }
        newAdditionCounts[eraID] = count
    }

    /// Whether an era's card offers "Listen in Apple Music": it has songs (or
    /// a playlist still in Apple Music), and it's a real era rather than
    /// sample data.
    ///
    /// Every listen button asks this each time it redraws, so it goes by the
    /// saved song count. Building the playlist (which sorts every moment) is
    /// only for an era that hasn't been counted yet.
    static func canListen(to era: Era) -> Bool {
        guard !era.isSample else { return false }
        if era.playlist?.isInAppleMusic == true { return true }
        if let count = era.songCount { return count > 0 }
        return !era.songs.isEmpty
    }

    /// The same, for a caller that already has `era.songs`.
    static func canListen(to era: Era, songs: [EraSong]) -> Bool {
        !era.isSample && (era.playlist?.isInAppleMusic == true || !songs.isEmpty)
    }

    /// Publishes or updates the era's playlist and returns its link, or
    /// `nil` when that isn't possible (see `state(for:)` for why). Taps on an
    /// era that's already publishing are ignored.
    func listen(to era: Era, music: MusicAccess, library: MusicLibraryAccess) async -> ListenResult? {
        // Sample eras have made-up songs, so there's nothing to publish.
        guard !era.isSample, let eraID = era.eraID, !(states[eraID]?.isBusy ?? false) else { return nil }
        guard music == .authorized else { return fail(eraID, .musicAccess(music)) }
        switch library {
        case .needsSubscription, .syncLibraryOff: return fail(eraID, .libraryAccess(library))
        // `.unknown` means the check itself failed, for example offline: try
        // anyway, and report it if Apple Music can't be reached.
        case .canAddToLibrary, .unknown: break
        }

        // The button's progress. A first publish shows every step; a tap on
        // an existing playlist stays quiet (`.checking`) unless it writes.
        var isUpdate = false
        func show(_ publishStep: PublishStep) {
            if publishStep == .creating { isUpdate = false }
            if publishStep == .updating { isUpdate = true }
            states[eraID] = .publishing(PublishProgress(step: publishStep, since: .now, isUpdate: isUpdate))
            #if DEBUG
            stepsTaken[eraID, default: []].append(publishStep)
            #endif
        }
        #if DEBUG
        stepsTaken[eraID] = []
        #endif

        states[eraID] = .checking(since: .now)
        // Which step is running, for the log if one fails.
        var step = "reading the saved playlist link"
        do {
            let ledger = PlaylistLedger(context: context)
            var link = try ledger.link(forEraID: eraID)
            let isFirstTap = link == nil
            if isFirstTap { show(.checking) }
            // Deleted in Apple Music since? The tap asks for it, so make it
            // again rather than open a dead link. This reads the on-device
            // library, not the network.
            step = "checking the playlist is still in the library"
            var wasEdited = false
            if let saved = link {
                if let current = try await publisher.playlist(id: saved.playlistID) {
                    wasEdited = PlaylistSync.userEdited(current, since: saved)
                } else {
                    link = nil
                }
            }
            step = "finding the era's songs in the catalog"
            if isFirstTap { show(.matching) }
            let eraSongs = era.songs
            let cached = CachedCatalogLookup(
                cache: try ArtworkFiller(context: context, resolver: ArtworkResolver(lookup: lookup)).cache(),
                live: lookup,
                songs: eraSongs.map(\.song)
            )
            let match = try await PlaylistSongMatcher.match(eraSongs, lookup: cached)
            guard !match.catalogIDs.isEmpty || link != nil else { return fail(eraID, .nothingPublishable) }

            step = (link == nil ? "creating the playlist" : "updating the playlist") + " with \(match.catalogIDs.count) songs"
            let sync = PlaylistSync(publisher: publisher)
            var name = era.playlist?.name ?? era.title
            // Another playlist can have the name: one still waiting for its new
            // name, one from before Caffy was reinstalled, or the user's own.
            if !wasEdited, link?.name != name {
                name = try await freeName(name, for: era, besides: link?.playlistID)
            }
            let description = Self.description(for: era, places: await PlaceNames.load())
            // Shown as an update only when `PlaylistSync` will write: a new
            // name or new songs, in a playlist the user hasn't edited (see
            // `PlaylistSync.publish`).
            if let link {
                if !wasEdited, link.name != name || link.songIDs != match.catalogIDs { show(.updating) }
            } else {
                show(.creating)
            }
            var outcome = try await sync.publish(name: name, description: description, songIDs: match.catalogIDs, link: link, now: now())
            if case .missing = outcome {
                // Deleted between the check above and the write: make it again.
                step = "creating the playlist again with \(match.catalogIDs.count) songs"
                show(.creating)
                outcome = try await sync.publish(name: name, description: description, songIDs: match.catalogIDs, link: nil, now: now())
            }
            guard let published = outcome.link else { return fail(eraID, .nothingPublishable) }
            let didWrite = switch outcome {
            case .created, .updated: true
            default: false
            }
            step = "saving the playlist link"
            if didWrite { show(.saving) }
            try ledger.save(published, forEraID: eraID)
            // A new playlist holds only Caffy's songs. (After an update, the
            // user hadn't edited it, or Caffy wouldn't have written.)
            if case .created = outcome {
                try ledger.setAppleMusicAdditions([], forEraID: eraID)
                try ledger.setAnnouncedAdditionKeys([], forEraID: eraID)
                setNewAdditions(0, forEraID: eraID)
            }
            guard let url = published.url else {
                #if DEBUG
                failureDetails[eraID] = "Playlist \(Self.describe(outcome)) (\(published.songIDs.count) songs), but Apple Music gave it no link to open."
                #endif
                Self.logger.error("Publishing \(eraID, privacy: .public): playlist \(published.playlistID, privacy: .public) was \(Self.describe(outcome), privacy: .public) with \(published.songIDs.count) songs, but Apple Music gave it no link to open")
                return fail(eraID, .couldNotReach)
            }

            let isFirstPublish = if case .created = outcome { true } else { false }
            if isFirstPublish { show(.cover) }
            let cover = await addCoverToAlbum(for: era, eraID: eraID, ledger: ledger)
            states[eraID] = .idle
            #if DEBUG
            failureDetails[eraID] = nil
            #endif
            // Off to the playlist now, perhaps to add songs, so coming back
            // looks for them right away (see `refreshAdditionsOnReturn`).
            lastAdditionsRead = nil
            return ListenResult(
                url: url, isFirstPublish: isFirstPublish, coverPhotoID: cover.photoID, coverIsInAlbum: cover.isInAlbum,
                didWrite: didWrite
            )
        } catch {
            #if DEBUG
            failureDetails[eraID] = "Failed while \(step): \(String(describing: error))"
            #endif
            Self.logger.error("Publishing \(eraID, privacy: .public) failed while \(step, privacy: .public): \(String(describing: error), privacy: .public)")
            context.rollback()
            return fail(eraID, .couldNotReach)
        }
    }

    /// `name`, or if another playlist in the library has it, the era's title
    /// with a closer date, and then a number. The same as long as the other
    /// playlists are, so tapping again doesn't rename anything.
    private func freeName(_ name: String, for era: Era, besides playlistID: String?) async throws -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: era.startDate)
        let month = "\(TemplateNarrator.shortMonthNames[parts.month! - 1]) \(parts.year!)"
        for candidate in [name, "\(era.title) · \(month)", "\(era.title) · \(parts.day!) \(month)"] {
            if try await !publisher.isNameTaken(candidate, besides: playlistID) { return candidate }
        }
        var number = 2
        while try await publisher.isNameTaken("\(name) \(number)", besides: playlistID) { number += 1 }
        return "\(name) \(number)"
    }

    private static func describe(_ outcome: PlaylistPublishOutcome) -> String {
        switch outcome {
        case .created: "created"
        case .updated: "updated"
        case .unchanged: "already up to date"
        case .userEdited: "left alone (edited in Apple Music)"
        case .missing: "missing"
        case .nothingToPublish: "not made (no songs)"
        }
    }

    /// Reads every playlist Caffy published and records, on each era, the
    /// songs the user added to it in Apple Music, so the app shows them too.
    ///
    /// Reads the on-device library only, and never writes to Apple Music. The
    /// playlists are found with one lookup, then read one at a time. A
    /// playlist that's gone, or can't be read, is skipped. For a playlist
    /// Caffy has no record of its tracks for (published before they were
    /// recorded), the playlist as it is now becomes the record, if it still
    /// has exactly the songs Caffy wrote.
    ///
    /// Called while a refresh is running, it makes that one go round once more
    /// instead of reading alongside it: the running one may already have
    /// passed a playlist that has changed since.
    func refreshAppleMusicAdditions(music: MusicAccess) async {
        guard music == .authorized else { return }
        guard !isRefreshingAdditions else {
            refreshAdditionsAgain = true
            return
        }
        isRefreshingAdditions = true
        defer { isRefreshingAdditions = false }
        repeat {
            refreshAdditionsAgain = false
            lastAdditionsRead = now()
            await readAppleMusicAdditions()
        } while refreshAdditionsAgain
    }

    /// `refreshAppleMusicAdditions`, for when the user comes back to Caffy.
    ///
    /// Switching between apps can bring them back every few seconds, so soon
    /// after a read this waits until `minimumRefreshInterval` has passed, and
    /// however often they came back meanwhile, reads once. Nothing is missed,
    /// and right after a listen, when they may well have added a song, it
    /// doesn't wait.
    func refreshAdditionsOnReturn(music: MusicAccess) async {
        guard !isWaitingToRefresh || lastAdditionsRead == nil else { return }
        let sinceRead = lastAdditionsRead.map { now().timeIntervalSince($0) }
        // A negative time means the clock was set back, so that says nothing.
        if let sinceRead, (0..<minimumRefreshInterval).contains(sinceRead) {
            isWaitingToRefresh = true
            try? await Task.sleep(for: .seconds(minimumRefreshInterval - sinceRead))
            isWaitingToRefresh = false
        }
        await refreshAppleMusicAdditions(music: music)
    }

    private func readAppleMusicAdditions() async {
        let ledger = PlaylistLedger(context: context)
        guard let saved = try? ledger.links(), !saved.isEmpty else { return }
        let found: [String: FoundPlaylist]
        do {
            found = try await publisher.findPlaylists(ids: saved.map(\.link.playlistID))
        } catch {
            // Couldn't read the library (say, it isn't ready): leave every playlist as is.
            Self.logger.error("Looking up the published playlists failed: \(String(describing: error), privacy: .public)")
            return
        }
        for (eraID, link) in saved where !(states[eraID]?.isBusy ?? false) {
            let fetched: PublishedPlaylist?
            do {
                if let playlist = found[link.playlistID] {
                    fetched = try await playlist.read()
                } else if (try? ledger.isMissingFromAppleMusic(forEraID: eraID)) == true {
                    fetched = nil
                } else {
                    // Newly gone. Ask for it alone before believing that,
                    // since it hides the playlist from the profile.
                    fetched = try await publisher.playlist(id: link.playlistID)
                }
            } catch {
                // Couldn't read it: leave it as is.
                continue
            }
            guard let playlist = fetched else {
                // Gone from the library, say deleted in Apple Music: the card
                // offers to listen again, and a tap makes it again. Unless a
                // tap is remaking it right now, or already has.
                guard !(states[eraID]?.isBusy ?? false),
                      (try? ledger.link(forEraID: eraID))?.playlistID == link.playlistID else { continue }
                try? ledger.setMissingFromAppleMusic(true, forEraID: eraID)
                setNewAdditions(0, forEraID: eraID)
                continue
            }
            try? ledger.setMissingFromAppleMusic(false, forEraID: eraID)
            if link.trackKeys == nil, let keys = PlaylistSync.confirmedKeys(of: playlist, songIDs: link.songIDs) {
                var recorded = link
                recorded.trackKeys = keys
                try? ledger.save(recorded, forEraID: eraID)
            }
            // Apple Music gave no link when it was published, but has one now.
            // Read again first: a tap may have saved a newer link meanwhile.
            if link.url == nil, let url = playlist.url, var current = try? ledger.link(forEraID: eraID),
               current.playlistID == link.playlistID, current.url == nil {
                current.url = url
                try? ledger.save(current, forEraID: eraID)
            }
            let addedTracks = PlaylistSync.addedByUser(playlist, since: link)
            let added = addedTracks.map {
                Song(id: $0.id, title: $0.title, artist: $0.artist, artworkURL: $0.artworkURL)
            }
            try? ledger.setAppleMusicAdditions(added, forEraID: eraID)
            let announced = (try? ledger.announcedAdditionKeys(forEraID: eraID)) ?? []
            setNewAdditions(Self.unannounced(addedTracks.map(\.key), announced: announced), forEraID: eraID)
        }
    }

    /// How many of `keys` aren't in `announced`, counting repeats: a song
    /// added twice, and announced once, has one new copy.
    static func unannounced(_ keys: [String], announced: [String]) -> Int {
        var remaining = Dictionary(announced.map { ($0, 1) }, uniquingKeysWith: +)
        return keys.filter { key in
            if let count = remaining[key], count > 0 {
                remaining[key] = count - 1
                return false
            }
            return true
        }.count
    }

    /// Puts the era's highlight photo in the cover album, once per playlist.
    /// After that the same photo is kept, even if the era's newest photo
    /// changes. The album is a convenience, so a failure (say, no Photos
    /// access) doesn't fail the publish: the guide just doesn't mention it.
    private func addCoverToAlbum(for era: Era, eraID: String, ledger: PlaylistLedger) async -> (photoID: String?, isInAlbum: Bool) {
        if let saved = try? ledger.coverPhotoID(forEraID: eraID) {
            return (saved, true)
        }
        guard let photoID = era.highlightMoment?.photoAssetIdentifier else { return (nil, false) }
        guard let album else { return (photoID, false) }
        do {
            try await album.add(photo: photoID)
            try ledger.setCoverPhotoID(photoID, forEraID: eraID)
            return (photoID, true)
        } catch {
            return (photoID, false)
        }
    }

    private func fail(_ eraID: String, _ failure: Failure) -> ListenResult? {
        states[eraID] = .failed(failure)
        return nil
    }

    /// The playlist's description in Apple Music: when, and where if the
    /// era's photos say.
    static func description(for era: Era, places: PlaceNames = .empty) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        let dates = "\(era.startDate.formatted(format)) – \(era.endDate?.formatted(format) ?? "now")"
        if let place = era.mainPlaceName(in: places) {
            return "Made by Caffy from the music you lived with in \(place), \(dates)."
        }
        return "Made by Caffy from the music you lived with, \(dates)."
    }
}

nonisolated extension Era {
    /// Songs the user added to this era's playlist in Apple Music, leaving
    /// out any already in `songs` (by title and artist), so none is listed
    /// twice.
    func appleMusicAdditions(besides songs: [Song]) -> [Song] {
        let listed = Set(songs.map { "\($0.title.lowercased())\u{1F}\($0.artist.lowercased())" })
        return (playlist?.addedInAppleMusic ?? []).filter {
            !listed.contains("\($0.title.lowercased())\u{1F}\($0.artist.lowercased())")
        }
    }

    /// The photo the era is remembered by: the big print in its collage,
    /// which is its newest moment with a photo.
    var highlightMoment: Moment? {
        moments.lazy
            .filter { $0.isLive && $0.photoAssetIdentifier != nil }
            .max { $0.date < $1.date }
    }

    /// The era's place: home, or a trip's main destination, as `places`
    /// names its centre. Sample eras, which have no centre, use the place
    /// most of their moments were at.
    func mainPlaceName(in places: PlaceNames) -> String? {
        if let latitude = centreLatitude, let longitude = centreLongitude,
           let name = places.name(at: Coordinate(latitude: latitude, longitude: longitude)) {
            return name.locality
        }
        let names = moments.filter(\.isLive).compactMap { $0.place?.name }
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }
}
