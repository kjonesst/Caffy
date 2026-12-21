import Foundation
import SwiftData

/// The playlist Caffy creates and keeps up to date for an era.
///
/// Once published, it's mirrored into the user's Apple Music library and
/// the `appleMusic…` fields say which playlist there it is. This model lives
/// in the derived store, which can be cleared and rebuilt, so the same link
/// is also kept in a `PublishedPlaylistRecord`, which survives that (see
/// `PlaylistLedger`).
///
/// Fields added after the first release are optional, so an existing
/// database gains them on its own when the app updates.
@Model
nonisolated final class CaffyPlaylist {
    /// The era's title with its when-label (see `EraContent.playlistName`).
    var name: String
    var lastUpdated: Date

    /// The era this playlist is built from. The other side of `Era.playlist`.
    var era: Era?

    /// The Apple Music library playlist's id. `nil` until published.
    var appleMusicID: String?
    /// Opens the playlist in Apple Music, when MusicKit gave a link.
    var appleMusicURL: URL?
    /// The catalog ids last published, in order.
    var publishedSongIDs: [String]?
    var lastPublished: Date?
    /// Songs the user added to the published playlist in Apple Music, in
    /// playlist order, as last read by `EraPublisher.refreshAppleMusicAdditions`.
    /// Shown with the era's songs. `nil` until read; read again on every
    /// launch and return to the app, so it's never kept anywhere durable.
    var addedInAppleMusic: [Song]?
    /// The linked playlist was gone from the Apple Music library when
    /// `EraPublisher.refreshAppleMusicAdditions` last looked, say because the
    /// user deleted it. The link is kept (a tap makes the playlist again), but
    /// the era no longer shows it as there. `nil` until read; cleared when a
    /// link is saved or the playlist is found again.
    var isMissingFromAppleMusic: Bool?

    init(name: String, lastUpdated: Date) {
        self.name = name
        self.lastUpdated = lastUpdated
    }

    var songs: [Song] { era?.songs.map(\.song) ?? [] }

    /// Published, and still in the Apple Music library as far as Caffy knows.
    var isInAppleMusic: Bool {
        appleMusicID != nil && isMissingFromAppleMusic != true
    }

    /// The published playlist this one is linked to, or `nil` if it isn't.
    /// `name` is the name it was published under.
    var link: PlaylistLink? {
        guard let appleMusicID else { return nil }
        return PlaylistLink(
            playlistID: appleMusicID,
            url: appleMusicURL,
            name: name,
            songIDs: publishedSongIDs ?? [],
            publishedAt: lastPublished ?? lastUpdated
        )
    }

    /// Links this playlist to a published one, which was just made or seen,
    /// so it's no longer missing. Only what changed is set.
    func apply(_ link: PlaylistLink) {
        assign(nil, to: \.isMissingFromAppleMusic)
        assign(link.playlistID, to: \.appleMusicID)
        assign(link.url, to: \.appleMusicURL)
        assign(link.songIDs, to: \.publishedSongIDs)
        assign(link.publishedAt, to: \.lastPublished)
    }
}
