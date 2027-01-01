import Foundation

/// What stands out about a season-sized home era, beyond when it was.
///
/// Every clue has to clearly stand out, or it's left out: a title that
/// doesn't match its playlist is worse than a plain one.
nonisolated struct SeasonFacts: Equatable, Sendable {
    /// The artist with the most songs in the playlist, well ahead of the next.
    var artist: String?
    /// A genre that's much bigger than usual, as the library spells it. Always
    /// one of `genrePhrases`.
    var genre: String?
    /// A place away from home the user kept going to. `nil` when there's none,
    /// the newest photo isn't from there (see `EraPreview`), or its name isn't
    /// known yet (see `UnnamedEra`).
    var visited: String?
    /// The town or suburb at home where most of the photos were taken. `nil`
    /// when they're spread out, when it's the same spot as the season before
    /// (see `newSpots`), when the photos on the card aren't all from there (see
    /// `EraPreview`), or when its name isn't known yet (see `UnnamedEra`).
    var spot: String?
    /// The most-played song's name, without anything in brackets.
    var song: String?

    /// How a title starts for the genre, such as "A folk".
    var genrePhrase: String? { genre.flatMap { Self.genrePhrases[$0.lowercased()] } }

    // MARK: - Artist

    /// `credits` is every artist credit in the library (see `DayFacts.leadArtist`).
    static func artist(of songs: [Song], credits: Set<String>, config: EraBuildConfig = .standard) -> String? {
        let ranked = artists(of: songs, credits: credits)
        guard let top = ranked.first, top.count >= config.seasonArtistMinSongs,
              Double(top.count) / Double(songs.count) >= config.seasonArtistShare,
              Double(top.count) >= Double(ranked.dropFirst().first?.count ?? 0) * config.seasonArtistLead
        else { return nil }
        return top.name
    }

    /// Artists by how many of `songs` are theirs, most first, then by name.
    static func artists(of songs: [Song], credits: Set<String>) -> [(name: String, count: Int)] {
        ranked(songs.map { DayFacts.leadArtist(of: $0.artist, credits: credits) })
    }

    // MARK: - Genre

    /// Apple's genre names, in lower case, to how a title says them. Genres
    /// that don't read well before a season aren't here, and are never used.
    static let genrePhrases: [String: String] = [
        "afrobeats": "An Afrobeats", "amapiano": "An amapiano", "ambient": "An ambient", "blues": "A blues",
        "chillout": "A chillout", "classical": "A classical", "country": "A country", "dance": "A dance", "disco": "A disco",
        "downtempo": "A downtempo", "drum & bass": "A drum and bass", "dubstep": "A dubstep", "electronic": "An electronic",
        "electronica": "An electronic", "folk": "A folk", "funk": "A funk", "gospel": "A gospel", "grunge": "A grunge",
        "hip-hop": "A hip-hop", "hip-hop/rap": "A hip-hop", "indie pop": "An indie pop", "indie rock": "An indie rock",
        "jazz": "A jazz", "k-pop": "A K-pop", "latin": "A Latin", "metal": "A metal", "pop": "A pop", "psychedelic": "A psychedelic",
        "punk": "A punk", "r&b/soul": "A soul", "rap": "A rap", "reggae": "A reggae", "rock": "A rock",
        "singer/songwriter": "A singer-songwriter", "soul": "A soul", "soundtrack": "A soundtrack", "techno": "A techno", "trance": "A trance"
    ]

    /// The playlist's biggest genre, when it's big enough and much bigger than
    /// in the `others`, the playlists of the user's other eras. Those are only
    /// worked out once the genre is big enough to compare.
    static func genre(of songs: [Song], others: @autoclosure () -> [[Song]], config: EraBuildConfig = .standard) -> String? {
        guard let top = genres(of: songs).first, genrePhrases[top.name.lowercased()] != nil,
              top.count >= config.seasonMinSongs,
              Double(top.count) / Double(songs.count) >= config.seasonGenreShare,
              let usual = usualShare(of: top.name, in: others(), config: config),
              Double(top.count) / Double(songs.count) >= usual * config.seasonGenreLead
        else { return nil }
        return top.name
    }

    static func genres(of songs: [Song]) -> [(name: String, count: Int)] {
        ranked(songs.compactMap { $0.genre?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    /// The genre's average share of `playlists`, or `nil` with too few of them
    /// to say what's usual.
    static func usualShare(of genre: String, in playlists: [[Song]], config: EraBuildConfig = .standard) -> Double? {
        let shares = playlists.filter { $0.count >= config.seasonMinSongs }.map { songs in
            Double(genres(of: songs).first { $0.name == genre }?.count ?? 0) / Double(songs.count)
        }
        guard shares.count >= config.seasonGenreMinEras else { return nil }
        return shares.reduce(0, +) / Double(shares.count)
    }

    // MARK: - Song

    /// The song played clearly more than any other, if its name is short. A
    /// long one isn't swapped for the next song, which stands out less.
    /// `playCounts` is by song id.
    static func song(of songs: [Song], playCounts: [String: Int], config: EraBuildConfig = .standard) -> String? {
        guard songs.count >= config.seasonMinSongs else { return nil }
        let ranked = songsByPlays(songs, playCounts: playCounts)
        guard let top = ranked.first, top.plays >= config.seasonSongMinPlays, top.name.count <= config.seasonSongMaxLength,
              Double(top.plays) >= Double(ranked.dropFirst().first?.plays ?? 0) * config.seasonSongLead
        else { return nil }
        return top.name
    }

    /// Songs by plays, most first, then by name. Versions of a song, such as
    /// "Roygbiv" and "Roygbiv [Mixed]", count as one, with the most-played's plays.
    static func songsByPlays(_ songs: [Song], playCounts: [String: Int]) -> [(name: String, plays: Int)] {
        var plays: [[String]: Int] = [:]
        for song in songs {
            let name = plainName(of: song.title)
            guard !name.isEmpty else { continue }
            plays[[name, song.artist], default: 0] = max(plays[[name, song.artist]] ?? 0, playCounts[song.id] ?? 0)
        }
        return plays
            .sorted { ($1.value, $0.key[0], $0.key[1]) < ($0.value, $1.key[0], $1.key[1]) }
            .map { (name: $0.key[0], plays: $0.value) }
    }

    /// A song's name up to the first bracket: "Teardrop" for "Teardrop (Live) [Mixed]".
    static func plainName(of title: String) -> String {
        title.prefix { $0 != "(" && $0 != "[" }.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Place

    /// Where the user went most often from home during `draft`: the place with
    /// photos on the most days, if that's enough of them. Trips aren't part of
    /// a home era, so these are day trips. The earliest place wins a tie.
    /// `minDays` is `seasonVisitMinDays` unless given.
    static func visitedPlace(
        of draft: EraDraft, byID: [String: PhotoMoment], home: HomeTimeline, calendar: Calendar,
        minDays: Int? = nil, config: EraBuildConfig = .standard
    ) -> Coordinate? {
        // Day trips often end at home, so their places aren't in `home.clusters`.
        // Each is known by its first photo's location, which later ones don't move.
        var places: [(centre: Coordinate, days: Set<Date>)] = []
        for moment in draft.momentIDs.compactMap({ byID[$0] }) {
            guard let coordinate = moment.coordinate, !home.isHome(coordinate, on: moment.start) else { continue }
            let day = calendar.startOfDay(for: moment.start)
            if let index = places.firstIndex(where: { $0.centre.distance(to: coordinate) <= config.placeClusterRadius }) {
                places[index].days.insert(day)
            } else {
                places.append((coordinate, [day]))
            }
        }
        guard let most = places.map(\.days.count).max(), most >= minDays ?? config.seasonVisitMinDays else { return nil }
        return places.first { $0.days.count == most }?.centre
    }

    /// The one spot at home where most of `draft`'s photos were taken, or
    /// `nil` when they're spread out. Photos away from home count towards the
    /// total, so an era of day trips has none.
    static func mainSpot(
        of draft: EraDraft, byID: [String: PhotoMoment], home: HomeTimeline, calendar: Calendar, config: EraBuildConfig = .standard
    ) -> Coordinate? {
        // Each is known by its first photo's location, like in `visitedPlace`.
        var spots: [(centre: Coordinate, moments: [PhotoMoment])] = []
        var total = 0
        for moment in draft.momentIDs.compactMap({ byID[$0] }) {
            guard let coordinate = moment.coordinate else { continue }
            total += moment.photoIDs.count
            guard home.isHome(coordinate, on: moment.start) else { continue }
            if let index = spots.firstIndex(where: { $0.centre.distance(to: coordinate) <= config.seasonSpotRadius }) {
                spots[index].moments.append(moment)
            } else {
                spots.append((coordinate, [moment]))
            }
        }
        func photos(_ moments: [PhotoMoment]) -> Int { moments.reduce(0) { $0 + $1.photoIDs.count } }
        guard let most = spots.map({ photos($0.moments) }).max(), most > 0,
              Double(most) / Double(total) >= config.seasonSpotMinShare,
              let spot = spots.first(where: { photos($0.moments) == most }),
              Set(spot.moments.map { calendar.startOfDay(for: $0.start) }).count >= config.seasonSpotMinDays
        else { return nil }
        // Named by its moment with the most photos: the first one can be at the edge.
        let busiest = spot.moments.map(\.photoIDs.count).max()
        return spot.moments.first { $0.photoIDs.count == busiest }?.coordinate
    }

    /// The main spots that are news, by era id: each era's `mainSpot`, when
    /// it isn't where the last era with one was too. Someone who lives in
    /// Newtown doesn't need every spring to be in Newtown.
    static func newSpots(
        of drafts: [EraDraft], byID: [String: PhotoMoment], home: HomeTimeline, calendar: Calendar, config: EraBuildConfig = .standard
    ) -> [String: Coordinate] {
        var spots: [String: Coordinate] = [:]
        var last: Coordinate?
        for draft in drafts.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) where draft.kind == .home {
            guard let spot = mainSpot(of: draft, byID: byID, home: home, calendar: calendar, config: config) else { continue }
            if last.map({ $0.distance(to: spot) > config.seasonSpotRadius }) ?? true { spots[draft.id] = spot }
            last = spot
        }
        return spots
    }

    // MARK: - Report

    /// What the clues were, for the coverage report: the numbers behind each
    /// rule, whether or not it was met.
    static func clueText(
        songs: [Song], others: [[Song]], credits: Set<String>, playCounts: [String: Int], config: EraBuildConfig = .standard
    ) -> String {
        func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }
        let total = Double(max(songs.count, 1))
        let artists = artists(of: songs, credits: credits).prefix(2).map { "\($0.name) \(percent(Double($0.count) / total))" }
        let genre = genres(of: songs).first.map { top in
            let usual = usualShare(of: top.name, in: others, config: config).map(percent) ?? "unknown"
            return "\(top.name) \(percent(Double(top.count) / total)) (usually \(usual))"
        }
        let plays = songsByPlays(songs, playCounts: playCounts).prefix(2).map { "\($0.name) \($0.plays)" }
        return "title clues: artists \(artists.isEmpty ? "none" : artists.joined(separator: ", "))"
            + " · genre \(genre ?? "none") · plays \(plays.isEmpty ? "none" : plays.joined(separator: ", "))"
    }

    private static func ranked(_ names: [String]) -> [(name: String, count: Int)] {
        Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { (name: $0.key, count: $0.value) }
    }
}
