import Foundation

/// True things about an era that don't clearly stand out.
///
/// An ordinary title never uses these (see `SeasonFacts`). They're for an era
/// whose title is already another's: saying who it was with, even if only
/// just, tells the two apart better than a date does.
nonisolated struct SpareClues: Equatable, Sendable {
    /// The artists with the most songs in the playlist, most first.
    var artists: [String] = []
    /// The most-played songs with short names, most played first.
    var songs: [String] = []
    /// The playlist's biggest genre. Always one of `SeasonFacts.genrePhrases`.
    var genre: String?
    /// Somewhere away from home the user went, if only for a day. `nil` when
    /// it's in `SeasonFacts.visited`, the newest photo isn't from there, or its
    /// name isn't known yet.
    var visited: String?

    var genrePhrase: String? { SeasonFacts(genre: genre).genrePhrase }

    init(artists: [String] = [], songs: [String] = [], genre: String? = nil, visited: String? = nil) {
        self.artists = artists
        self.songs = songs
        self.genre = genre
        self.visited = visited
    }

    /// What a playlist says. `credits` is every artist credit in the library
    /// (see `DayFacts.leadArtist`), and `playCounts` is by song id.
    init(playlist: [Song], credits: Set<String>, playCounts: [String: Int], config: EraBuildConfig = .standard) {
        artists = SeasonFacts.artists(of: playlist, credits: credits)
            .filter { $0.count >= config.spareArtistMinSongs && !$0.name.isEmpty }
            .prefix(config.spareClueLimit).map(\.name)
        songs = SeasonFacts.songsByPlays(playlist, playCounts: playCounts)
            .filter { $0.plays >= config.spareSongMinPlays && $0.name.count <= config.seasonSongMaxLength }
            .prefix(config.spareClueLimit).map(\.name)
        if let top = SeasonFacts.genres(of: playlist).first, SeasonFacts.genrePhrases[top.name.lowercased()] != nil,
           playlist.count >= config.seasonMinSongs, Double(top.count) / Double(playlist.count) >= config.spareGenreShare {
            genre = top.name
        }
    }
}
