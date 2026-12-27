import Foundation

/// One track in a published playlist, as the library reports it back.
///
/// `id` is the library's id for the track, which isn't the catalog id the
/// song was added with, so tracks are compared by title and artist.
nonisolated struct PublishedTrack: Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    /// Cover art, so songs the user added in Apple Music can be shown in
    /// Caffy too (see `PlaylistSync.addedByUser`).
    var artworkURL: URL? = nil

    /// How `PublishedPlaylist.trackKeys` and `PlaylistLink.trackKeys` name
    /// this track.
    var key: String { "\(title)\u{1F}\(artist)" }
}

/// A playlist in the user's Apple Music library, as Caffy last saw it.
nonisolated struct PublishedPlaylist: Hashable, Sendable {
    /// The library's id for the playlist. Caffy keeps it to find the
    /// playlist again; names can repeat, so it never looks one up by name.
    let id: String
    var name: String
    /// A link that opens the playlist in Apple Music, when MusicKit gives one.
    var url: URL?
    /// In playlist order.
    var tracks: [PublishedTrack]

    /// The tracks as `PlaylistLink.trackKeys` records them: title and artist,
    /// in order. Library ids aren't catalog ids, so this is how what's in the
    /// playlist now is compared with what Caffy put there.
    var trackKeys: [String] {
        tracks.map(\.key)
    }
}

/// A playlist known to be in the library, whose songs haven't been read yet.
nonisolated struct FoundPlaylist: Sendable {
    /// Reads the playlist with its songs, without looking it up again.
    let read: @Sendable () async throws -> PublishedPlaylist
}

nonisolated enum PlaylistPublishingError: Error, Equatable {
    /// No playlist in the library has this id, for example because the user
    /// deleted it.
    case playlistNotFound(id: String)
    /// These catalog ids didn't come back from the catalog.
    case songsNotInCatalog(ids: [String])
}

/// Writes Caffy's playlists into the user's Apple Music library.
///
/// A protocol, like `ListeningSource`, so publishing can be tested without a
/// library: `LivePlaylistPublisher` is the real one, and tests use a fake.
/// Songs go in as Apple Music catalog ids, in playlist order.
///
/// Caffy only ever changes playlists it created, so every call but `create`
/// takes the id `create` returned.
nonisolated protocol PlaylistPublishing: Sendable {
    func create(name: String, description: String?, catalogIDs: [String]) async throws -> PublishedPlaylist

    /// The playlist as it is now, or `nil` when no playlist has this id.
    func playlist(id: String) async throws -> PublishedPlaylist?

    /// Looks up many playlists at once, by id. One that isn't found is left
    /// out. Songs are read afterwards, one playlist at a time, so they aren't
    /// all held in memory and one that can't be read doesn't stop the rest.
    func findPlaylists(ids: [String]) async throws -> [String: FoundPlaylist]

    /// Sets the playlist's tracks to exactly `catalogIDs`.
    func replaceTracks(of id: String, with catalogIDs: [String]) async throws -> PublishedPlaylist

    func rename(_ id: String, to name: String) async throws -> PublishedPlaylist

    /// Whether another playlist in the library, Caffy's or not, already has
    /// this name (compared by `EraContent.nameKey`). `id` is the playlist the
    /// name is for, if it exists.
    func isNameTaken(_ name: String, besides id: String?) async throws -> Bool
}

/// What Caffy remembers about a playlist it published: enough to find it
/// again and to tell whether it needs updating.
nonisolated struct PlaylistLink: Hashable, Sendable {
    var playlistID: String
    var url: URL?
    var name: String
    /// The catalog ids last published, in order.
    var songIDs: [String]
    var publishedAt: Date
    /// The playlist's tracks just after Caffy last wrote them, as
    /// `PublishedPlaylist.trackKeys`. If the playlist's tracks differ from
    /// these later, the user has edited it. `nil` when Caffy couldn't
    /// confirm them (see `PlaylistSync.confirmedKeys`), and for playlists
    /// published before this was recorded.
    var trackKeys: [String]? = nil
}

/// How a publish went.
nonisolated enum PlaylistPublishOutcome: Equatable, Sendable {
    case created(PlaylistLink)
    case updated(PlaylistLink, renamed: Bool, tracksReplaced: Bool)
    /// Name and songs were already as published, so nothing was written.
    case unchanged(PlaylistLink)
    /// The linked playlist is gone from the library. It isn't made again:
    /// the user may have deleted it on purpose.
    case missing(PlaylistLink)
    /// The user changed the playlist in Apple Music since Caffy last wrote
    /// it: its tracks, their order, or its name. Caffy leaves it as it is,
    /// so nothing the user did is undone.
    case userEdited(PlaylistLink)
    /// No songs and no playlist yet, so none is made.
    case nothingToPublish

    /// The link to keep afterwards, if any.
    var link: PlaylistLink? {
        switch self {
        case .created(let link), .updated(let link, _, _), .unchanged(let link), .userEdited(let link): link
        case .missing, .nothingToPublish: nil
        }
    }
}

/// Decides how to bring one playlist up to date, and does it.
///
/// Writes only what changed: nothing when the name and songs match what was
/// published, a rename and/or a full track replacement otherwise. A new
/// playlist is only made when there's no link yet and there are songs.
///
/// A playlist the user has edited in Apple Music since Caffy last wrote it is
/// never written again: replacing its tracks would undo their changes. Caffy
/// can only tell when it recorded the playlist's tracks after its last write
/// (`PlaylistLink.trackKeys`); playlists without that record are updated as
/// before, once, and recorded from then on.
nonisolated struct PlaylistSync: Sendable {
    let publisher: any PlaylistPublishing

    func publish(
        name: String,
        description: String?,
        songIDs: [String],
        link: PlaylistLink?,
        now: Date
    ) async throws -> PlaylistPublishOutcome {
        guard let link else {
            guard !songIDs.isEmpty else { return .nothingToPublish }
            let created = try await publisher.create(name: name, description: description, catalogIDs: songIDs)
            return .created(PlaylistLink(
                playlistID: created.id, url: created.url, name: created.name, songIDs: songIDs, publishedAt: now,
                trackKeys: Self.confirmedKeys(of: created, songIDs: songIDs)
            ))
        }

        let renames = link.name != name
        let replacesTracks = link.songIDs != songIDs
        guard renames || replacesTracks else { return .unchanged(link) }
        guard let current = try await publisher.playlist(id: link.playlistID) else { return .missing(link) }
        if Self.userEdited(current, since: link) { return .userEdited(link) }

        var updated = link
        // Until Caffy writes again, the playlist as it is now is the baseline.
        updated.trackKeys = link.trackKeys ?? Self.confirmedKeys(of: current, songIDs: link.songIDs)
        if replacesTracks {
            let playlist = try await publisher.replaceTracks(of: link.playlistID, with: songIDs)
            updated.songIDs = songIDs
            updated.url = playlist.url ?? updated.url
            updated.trackKeys = Self.confirmedKeys(of: playlist, songIDs: songIDs)
        }
        if renames {
            let playlist = try await publisher.rename(link.playlistID, to: name)
            // The same id as before, as far as anyone knows.
            updated.playlistID = playlist.id
            updated.name = playlist.name
            updated.url = playlist.url ?? updated.url
        }
        updated.publishedAt = now
        return .updated(updated, renamed: renames, tracksReplaced: replacesTracks)
    }

    /// Whether the user changed the playlist since Caffy last wrote it: its
    /// name, or (when Caffy recorded them) its tracks or their order.
    static func userEdited(_ playlist: PublishedPlaylist, since link: PlaylistLink) -> Bool {
        if playlist.name != link.name { return true }
        guard let published = link.trackKeys else { return false }
        return playlist.trackKeys != published
    }

    /// The playlist's track keys, but only when they account for every song
    /// Caffy wrote. Right after a write, Apple Music can still be syncing and
    /// report fewer tracks; recording those would later look like the user
    /// removing songs, and Caffy would stop updating the playlist for good.
    /// So an incomplete answer records nothing, and the next write tries again.
    static func confirmedKeys(of playlist: PublishedPlaylist, songIDs: [String]) -> [String]? {
        playlist.tracks.count == songIDs.count ? playlist.trackKeys : nil
    }

    /// The tracks the user added to the playlist in Apple Music since Caffy
    /// last wrote it, in playlist order: every track beyond those Caffy
    /// recorded (a song Caffy put in once and the user added again counts
    /// once more). Empty when Caffy has no record of its tracks to compare
    /// with, rather than guessing.
    static func addedByUser(_ playlist: PublishedPlaylist, since link: PlaylistLink) -> [PublishedTrack] {
        guard let published = link.trackKeys else { return [] }
        var remaining = Dictionary(published.map { ($0, 1) }, uniquingKeysWith: +)
        return playlist.tracks.filter { track in
            if let count = remaining[track.key], count > 0 {
                remaining[track.key] = count - 1
                return false
            }
            return true
        }
    }
}
