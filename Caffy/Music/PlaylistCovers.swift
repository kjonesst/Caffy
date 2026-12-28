import MusicKit
import os

/// Reads the covers Apple Music shows for playlists in the user's library.
///
/// The covers stay MusicKit's `Artwork`, to be drawn with `ArtworkImage`: a
/// library item's artwork may have no ordinary web address to load.
nonisolated enum PlaylistCovers {
    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "covers")

    /// The covers of the playlists with these library ids, by id. A playlist
    /// that has none, or is gone from the library, is left out. Empty without
    /// Apple Music access, which is never asked for here. `nil` when the
    /// library couldn't be read, so covers already showing can be kept.
    @concurrent
    static func load(playlistIDs: [String]) async -> [String: Artwork]? {
        guard !playlistIDs.isEmpty, MusicAuthorization.currentStatus == .authorized else { return [:] }
        var request = MusicLibraryRequest<Playlist>()
        request.filter(matching: \.id, memberOf: playlistIDs.map { MusicItemID($0) })
        var covers: [String: Artwork] = [:]
        do {
            var page: MusicItemCollection<Playlist>? = try await request.response().items
            while let current = page {
                for playlist in current {
                    covers[playlist.id.rawValue] = playlist.artwork
                }
                page = current.hasNextBatch ? try await current.nextBatch() : nil
            }
        } catch {
            logger.error("Reading playlist covers failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        // Counts only: says whether Apple Music gives covers it made itself.
        logger.info("Apple Music gave covers for \(covers.count) of \(playlistIDs.count) playlists")
        return covers
    }
}
