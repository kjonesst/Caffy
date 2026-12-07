import Foundation
import Observation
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
        case publishing
        case failed(Failure)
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
    }

    private(set) var states: [String: State] = [:]

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let publisher: any PlaylistPublishing
    @ObservationIgnored private let lookup: any CatalogSongLookup
    @ObservationIgnored private let album: (any CoverAlbum)?
    @ObservationIgnored private let now: () -> Date

    init(
        context: ModelContext,
        publisher: any PlaylistPublishing,
        lookup: any CatalogSongLookup,
        album: (any CoverAlbum)? = nil,
        now: @escaping () -> Date = { .now }
    ) {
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

    /// Whether an era's card offers "Listen in Apple Music": it has songs (or
    /// a playlist already), and it's a real era rather than sample data.
    static func canListen(to era: Era) -> Bool {
        canListen(to: era, songs: era.songs)
    }

    /// The same, for a caller that already has `era.songs`, which is costly
    /// to work out (it sorts every moment).
    static func canListen(to era: Era, songs: [EraSong]) -> Bool {
        !era.isSample && (era.playlist?.appleMusicID != nil || !songs.isEmpty)
    }

    /// Publishes or updates the era's playlist and returns its link, or
    /// `nil` when that isn't possible (see `state(for:)` for why). Taps on an
    /// era that's already publishing are ignored.
    func listen(to era: Era, music: MusicAccess, library: MusicLibraryAccess) async -> ListenResult? {
        // Sample eras have made-up songs, so there's nothing to publish.
        guard !era.isSample, let eraID = era.eraID, states[eraID] != .publishing else { return nil }
        guard music == .authorized else { return fail(eraID, .musicAccess(music)) }
        switch library {
        case .needsSubscription, .syncLibraryOff: return fail(eraID, .libraryAccess(library))
        // `.unknown` means the check itself failed, for example offline: try
        // anyway, and report it if Apple Music can't be reached.
        case .canAddToLibrary, .unknown: break
        }

        states[eraID] = .publishing
        do {
            let ledger = PlaylistLedger(context: context)
            var link = try ledger.link(forEraID: eraID)
            // Deleted in Apple Music since? The tap asks for it, so make it
            // again rather than open a dead link. This reads the on-device
            // library, not the network.
            if let saved = link, try await publisher.playlist(id: saved.playlistID) == nil {
                link = nil
            }
            let eraSongs = era.songs
            let cached = CachedCatalogLookup(
                cache: try ArtworkFiller(context: context, resolver: ArtworkResolver(lookup: lookup)).cache(),
                live: lookup,
                songs: eraSongs.map(\.song)
            )
            let match = try await PlaylistSongMatcher.match(eraSongs, lookup: cached)
            guard !match.catalogIDs.isEmpty || link != nil else { return fail(eraID, .nothingPublishable) }

            let sync = PlaylistSync(publisher: publisher)
            let name = era.title
            let description = Self.description(for: era)
            var outcome = try await sync.publish(name: name, description: description, songIDs: match.catalogIDs, link: link, now: now())
            if case .missing = outcome {
                // Deleted between the check above and the write: make it again.
                outcome = try await sync.publish(name: name, description: description, songIDs: match.catalogIDs, link: nil, now: now())
            }
            guard let published = outcome.link else { return fail(eraID, .nothingPublishable) }
            try ledger.save(published, forEraID: eraID)
            // A new playlist holds only Caffy's songs. (After an update, the
            // user hadn't edited it, or Caffy wouldn't have written.)
            if case .created = outcome {
                try ledger.setAppleMusicAdditions([], forEraID: eraID)
            }
            guard let url = published.url else { return fail(eraID, .couldNotReach) }

            let cover = await addCoverToAlbum(for: era, eraID: eraID, ledger: ledger)
            states[eraID] = .idle
            let isFirstPublish = if case .created = outcome { true } else { false }
            return ListenResult(
                url: url, isFirstPublish: isFirstPublish, coverPhotoID: cover.photoID, coverIsInAlbum: cover.isInAlbum
            )
        } catch {
            context.rollback()
            return fail(eraID, .couldNotReach)
        }
    }

    /// Reads every playlist Caffy published and records, on each era, the
    /// songs the user added to it in Apple Music, so the app shows them too.
    ///
    /// Reads the on-device library only, one playlist at a time, and never
    /// writes to Apple Music. A playlist that's gone, or can't be read, is
    /// skipped. For a playlist Caffy has no record of its tracks for
    /// (published before they were recorded), the playlist as it is now
    /// becomes the record, if it still has exactly the songs Caffy wrote.
    func refreshAppleMusicAdditions(music: MusicAccess) async {
        guard music == .authorized else { return }
        let ledger = PlaylistLedger(context: context)
        guard let saved = try? ledger.links() else { return }
        for (eraID, link) in saved where states[eraID] != .publishing {
            guard let playlist = try? await publisher.playlist(id: link.playlistID) else { continue }
            if link.trackKeys == nil, let keys = PlaylistSync.confirmedKeys(of: playlist, songIDs: link.songIDs) {
                var recorded = link
                recorded.trackKeys = keys
                try? ledger.save(recorded, forEraID: eraID)
            }
            let added = PlaylistSync.addedByUser(playlist, since: link).map {
                Song(id: $0.id, title: $0.title, artist: $0.artist, artworkURL: $0.artworkURL)
            }
            try? ledger.setAppleMusicAdditions(added, forEraID: eraID)
        }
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
    static func description(for era: Era) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        let dates = "\(era.startDate.formatted(format)) – \(era.endDate?.formatted(format) ?? "now")"
        if let place = era.mainPlaceName {
            return "Made by Caffy from the music you lived with in \(place), \(dates)."
        }
        return "Made by Caffy from the music you lived with, \(dates)."
    }
}

extension Era {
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

    /// The place most of the era's moments were at, if they have places.
    var mainPlaceName: String? {
        let names = moments.filter(\.isLive).compactMap { $0.place?.name }
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }
}
