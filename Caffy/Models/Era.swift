import Foundation
import SwiftData

/// A stretch of the user's life, told through its photos and its music.
///
/// Eras are Caffy's main unit: Home shows one card per era, Library places each
/// one on the genre river, and each era owns one self-updating playlist.
///
/// Fields added after the first release are optional or have a default, so
/// an existing database gains them on its own when the app updates. Add them
/// to `Values` too, or a sync won't save them.
///
/// `nonisolated` so a sync can read eras off the main actor, in a context of
/// its own. Objects never leave the context they were read in.
@Model
nonisolated final class Era {
    /// The id of the `EraDraft` this was saved from, so the next sync can find
    /// it again. `nil` for sample data.
    var eraID: String?

    /// `EraKind`'s raw value. Saved as text rather than the enum, so adding
    /// kinds later never stops an existing database from opening. Use `kind`.
    var kindRaw: String = "home"

    /// Frozen eras are never re-cut, renamed or recoloured again, except that
    /// the title gets its places once they're known (see `hasUnknownPlaces`),
    /// is written again if `cardPhotos` change, and was once (see
    /// `EraStore.retitledFrozenErasKey` and the keys after it).
    var isFrozen: Bool = false

    /// Whether the title was written before all the era's places had been
    /// looked up (offline, say), so it's written again once they have. `nil`
    /// for sample data and eras saved before this was kept.
    var hasUnknownPlaces: Bool?

    /// `EraBoundaryReason`'s raw value: why the era starts where it does.
    var startReasonRaw: String?

    /// The middle of the era's place: home, or a trip's main destination.
    var centreLatitude: Double?
    var centreLongitude: Double?

    var title: String

    /// The short handwritten label on the card, such as "2026" or "way back".
    var whenLabel: String

    /// One line on how the user's listening changed in this era.
    var summary: String

    var startDate: Date

    /// `nil` for the era the user is living through now.
    var endDate: Date?

    /// The card's colours, as saved.
    ///
    /// Saved as a new, optional `colors` attribute because `palette` used to
    /// be saved as an enum. SwiftData saves a struct as one column per field,
    /// and an existing database can only gain those columns on its own if
    /// they may be empty; otherwise it fails to open. Use `palette`.
    private var colors: EraPalette?

    /// The card's colours, as they show today (see `EraPalette.current`).
    /// Eras saved before palettes became colours show rust.
    var palette: EraPalette {
        get { colors?.current ?? .rust }
        set { colors = newValue }
    }

    /// Songs added to the library during this era, best first (see
    /// `LibraryAdditions`). `nil` until a sync with music access has looked.
    /// Once the era is frozen, it takes these once and then keeps them.
    var addedSongs: [EraSong]?

    /// Songs played near this era's moments that its playlist leaves out,
    /// because they belong to the era they were added in (see
    /// `SeededSongHomes`), sorted. `nil` until a sync has worked it out, and
    /// then nothing is left out.
    var returnedSongIDs: [String]?

    /// How many of the playlist's songs belong to each genre, for the genre
    /// river. Counted when a sync saves the era's songs, so the Library never
    /// has to build every playlist to draw the river. `nil` until counted.
    var genreCounts: [GenreCount]?

    /// How many songs the era's playlist has (`songs.count`). Counted with
    /// `genreCounts`, so Home and Library can hide eras with no songs without
    /// building every playlist. `nil` until counted.
    var songCount: Int?

    /// The playlist's first songs, as many as the era's card on Home lists
    /// (`cardSongLimit`). Saved with `songCount`, so Home doesn't build every
    /// playlist to open. `nil` until saved. Use `cardList`.
    var cardSongs: [Song]?

    /// The photos in the era's collage on Home, newest first; the first also
    /// stands for the era in Library. The title only names places these show
    /// (see `EraPreview`). Saved so neither has to read all of an era's
    /// moments. `nil` until saved. Use `collagePhotos`.
    var cardPhotos: [CardPhoto]?

    /// The photos and songs in this era. Deleting an era deletes its moments.
    @Relationship(deleteRule: .cascade, inverse: \Moment.era)
    var moments: [Moment] = []

    /// The self-updating playlist Caffy keeps for this era.
    @Relationship(deleteRule: .cascade, inverse: \CaffyPlaylist.era)
    var playlist: CaffyPlaylist?

    init(
        title: String,
        whenLabel: String,
        summary: String,
        startDate: Date,
        endDate: Date? = nil,
        palette: EraPalette
    ) {
        self.title = title
        self.whenLabel = whenLabel
        self.summary = summary
        self.startDate = startDate
        self.endDate = endDate
        self.colors = palette
    }

    var isCurrent: Bool { endDate == nil }

    /// Whether Home and Library show this era: it has songs, or the user
    /// added some to its playlist in Apple Music. An era not counted yet
    /// shows, so nothing disappears before a sync has counted it.
    var hasSongs: Bool {
        songCount != 0 || !(playlist?.addedInAppleMusic ?? []).isEmpty
    }

    /// Whether this is one of the example eras shown before photo access is
    /// granted, rather than an era built from the user's own photos. Sample
    /// eras run through the real pipeline, so they have an `eraID` too: it
    /// comes from their sample moments, whose ids all start with
    /// `SampleData.idPrefix`.
    var isSample: Bool {
        guard let eraID else { return true }
        return eraID.hasPrefix(SampleData.idPrefix)
    }

    var kind: EraKind {
        get { EraKind(rawValue: kindRaw) ?? .home }
        set { kindRaw = newValue.rawValue }
    }

    /// SwiftData doesn't keep to-many relationships in any order, so sort here.
    /// Moments a sync has just deleted are left out (see `isLive`).
    var momentsNewestFirst: [Moment] {
        moments.filter(\.isLive).sorted { $0.date > $1.date }
    }

    /// The newest moment, found without sorting them all.
    var newestMoment: Moment? {
        moments.lazy.filter(\.isLive).max { $0.date < $1.date }
    }

    /// The era's playlist: songs played near its moments, then songs added to
    /// the library during it, without repeats (see `EraPlaylist`).
    ///
    /// This is computed rather than stored, so the music "updates itself"
    /// whenever a new moment joins the era.
    var songs: [EraSong] {
        songs(in: momentsNewestFirst)
    }

    /// The playlist from already-sorted moments. Views that also need the
    /// sorted moments call this, so the moments are sorted only once.
    func songs(in momentsNewestFirst: [Moment]) -> [EraSong] {
        EraPlaylist.build(
            momentSongs: momentsNewestFirst.map(\.matches),
            added: addedSongs ?? [],
            returned: Set(returnedSongIDs ?? [])
        )
    }

    /// How many songs the era's card on Home lists before "See all".
    static let cardSongLimit = 10

    /// The songs the era's card lists, and how many there are in all.
    ///
    /// Usually these are saved. The playlist is only built for an era saved
    /// before they were, or one the user added songs to in Apple Music:
    /// those are checked against the whole playlist, so none counts twice.
    var cardList: (songs: [Song], total: Int) {
        if let cardSongs, let songCount, (playlist?.addedInAppleMusic ?? []).isEmpty {
            return (cardSongs, songCount)
        }
        let songs = songs.map(\.song)
        let all = songs + appleMusicAdditions(besides: songs)
        return (Array(all.prefix(Self.cardSongLimit)), all.count)
    }

    /// How many photos the era's collage shows at most.
    static let cardPhotoLimit = 5

    /// The photos in the era's collage, newest first. The moments are only
    /// read for an era saved before these were.
    var collagePhotos: [CardPhoto] { cardPhotos ?? newestPhotos }

    /// The newest moments' photos, worked out from the moments. Moments at
    /// the same time go by id, so the order is the same every time.
    ///
    /// Each date and id is read once, before sorting: reading a saved property
    /// is far slower than comparing two values, and a sync does this for
    /// every era.
    var newestPhotos: [CardPhoto] {
        moments.filter(\.isLive)
            .map { (date: $0.date, id: $0.momentID ?? "", moment: $0) }
            .sorted { ($0.date, $0.id) > ($1.date, $1.id) }
            .prefix(Self.cardPhotoLimit)
            .map { CardPhoto(assetIdentifier: $0.moment.photoAssetIdentifier, date: $0.date, aspectRatio: $0.moment.photoAspectRatio) }
    }

    /// Saves what Home and Library show of the playlist (`songs`), so they
    /// don't have to build it.
    func saveCounts(of songs: [EraSong]) {
        assign(GenreRiver.EraMix(songs: songs).saved, to: \.genreCounts)
        assign(songs.count, to: \.songCount)
        assign(songs.prefix(Self.cardSongLimit).map(\.song), to: \.cardSongs)
    }
}

nonisolated extension Era {
    /// Saved eras with their moments and playlists, all read now. Use this
    /// to read eras in a background context while a sync may be running:
    /// SwiftData normally reads an era's moments and playlist only when
    /// they're first asked for, and crashes if a sync has deleted them by then.
    static func fetchWhole(where predicate: Predicate<Era>? = nil, in context: ModelContext) throws -> [Era] {
        var descriptor = FetchDescriptor<Era>(predicate: predicate)
        descriptor.relationshipKeyPathsForPrefetching = [\.moments, \.playlist]
        return try context.fetch(descriptor)
    }

    /// Copies an era worked out by the pipeline, except its moments and
    /// playlist. Only what changed is set (see `assign`).
    func update(from built: BuiltEra) {
        let draft = built.draft
        assign(draft.id, to: \.eraID)
        assign(draft.kind.rawValue, to: \.kindRaw)
        assign(built.isFrozen, to: \.isFrozen)
        assign(built.hasUnknownPlaces, to: \.hasUnknownPlaces)
        assign(draft.startReason.rawValue, to: \.startReasonRaw)
        assign(draft.centre?.latitude, to: \.centreLatitude)
        assign(draft.centre?.longitude, to: \.centreLongitude)
        assign(built.content.title, to: \.title)
        assign(built.content.whenLabel, to: \.whenLabel)
        assign(built.content.summary, to: \.summary)
        assign(draft.start, to: \.startDate)
        assign(draft.end, to: \.endDate)
        assign(built.palette, to: \.colors)
        assign(built.returnedSongIDs.sorted(), to: \.returnedSongIDs)
    }

    /// This era as the pipeline needs it once frozen, or `nil` for an era the
    /// pipeline didn't make (sample data).
    var frozen: FrozenEra? {
        guard let eraID else { return nil }
        let centre = both(centreLatitude, centreLongitude).map { Coordinate(latitude: $0, longitude: $1) }
        // Oldest first with the id breaking ties, the pipeline's own order.
        let momentIDs = moments
            .compactMap { moment in moment.momentID.map { (date: moment.date, id: $0) } }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            .map(\.id)
        let draft = EraDraft(
            id: eraID,
            kind: kind,
            momentIDs: momentIDs,
            start: startDate,
            end: endDate,
            centre: centre,
            startReason: startReasonRaw.flatMap(EraBoundaryReason.init(rawValue:)) ?? .firstMoment
        )
        return FrozenEra(
            draft: draft,
            content: EraContent(title: title, summary: summary, whenLabel: whenLabel),
            palette: palette,
            addedSongIDs: Set((addedSongs ?? []).map(\.song.id)),
            hasUnknownPlaces: hasUnknownPlaces,
            cardPhotoIDs: cardPhotos?.map(\.assetIdentifier)
        )
    }
}

nonisolated extension Era {
    /// Every attribute, as plain values that can move between contexts (see
    /// `EraChanges`).
    struct Values: Sendable {
        private let eraID: String?
        private let kindRaw: String
        private let isFrozen: Bool
        private let hasUnknownPlaces: Bool?
        private let startReasonRaw: String?
        private let centreLatitude: Double?
        private let centreLongitude: Double?
        private let title: String
        private let whenLabel: String
        private let summary: String
        private let startDate: Date
        private let endDate: Date?
        private let colors: EraPalette?
        private let addedSongs: [EraSong]?
        private let returnedSongIDs: [String]?
        private let genreCounts: [GenreCount]?
        private let songCount: Int?
        private let cardSongs: [Song]?
        private let cardPhotos: [CardPhoto]?

        init(_ era: Era) {
            eraID = era.eraID
            kindRaw = era.kindRaw
            isFrozen = era.isFrozen
            hasUnknownPlaces = era.hasUnknownPlaces
            startReasonRaw = era.startReasonRaw
            centreLatitude = era.centreLatitude
            centreLongitude = era.centreLongitude
            title = era.title
            whenLabel = era.whenLabel
            summary = era.summary
            startDate = era.startDate
            endDate = era.endDate
            colors = era.colors
            addedSongs = era.addedSongs
            returnedSongIDs = era.returnedSongIDs
            genreCounts = era.genreCounts
            songCount = era.songCount
            cardSongs = era.cardSongs
            cardPhotos = era.cardPhotos
        }

        /// A new era with these values, not yet in any context.
        func makeEra() -> Era {
            let era = Era(title: title, whenLabel: whenLabel, summary: summary, startDate: startDate, palette: colors ?? .rust)
            apply(to: era)
            return era
        }

        /// Sets only what's different.
        func apply(to era: Era) {
            era.assign(eraID, to: \.eraID)
            era.assign(kindRaw, to: \.kindRaw)
            era.assign(isFrozen, to: \.isFrozen)
            era.assign(hasUnknownPlaces, to: \.hasUnknownPlaces)
            era.assign(startReasonRaw, to: \.startReasonRaw)
            era.assign(centreLatitude, to: \.centreLatitude)
            era.assign(centreLongitude, to: \.centreLongitude)
            era.assign(title, to: \.title)
            era.assign(whenLabel, to: \.whenLabel)
            era.assign(summary, to: \.summary)
            era.assign(startDate, to: \.startDate)
            era.assign(endDate, to: \.endDate)
            era.assign(colors, to: \.colors)
            era.assign(addedSongs, to: \.addedSongs)
            era.assign(returnedSongIDs, to: \.returnedSongIDs)
            era.assign(genreCounts, to: \.genreCounts)
            era.assign(songCount, to: \.songCount)
            era.assign(cardSongs, to: \.cardSongs)
            era.assign(cardPhotos, to: \.cardPhotos)
        }
    }
}

/// Both values, or `nil` if either is missing.
private nonisolated func both<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}
