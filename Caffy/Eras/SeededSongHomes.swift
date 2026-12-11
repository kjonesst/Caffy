import Foundation

/// Decides which era a seeded-only song belongs to. A pure function.
///
/// A seeded play is a song's last-played date from before Caffy was recording,
/// one per song. Old favourites replayed recently all have theirs in the
/// newest era, which says little about that era. So a song whose only near
/// evidence in an era is seeded (`EraPlaylist.NearEvidence.isSeededOnly`)
/// belongs where it was discovered:
///
/// - Added to the library close to that play, it's a discovery, and stays.
/// - Added long before, it goes back to the era it was added in.
///
/// It only goes back when that era really has it among its library additions.
/// Filters (bulk days, album adds), gaps between eras and frozen eras' fixed
/// additions can all mean no era does, and then it stays: no song ever
/// disappears from Caffy. The same holds whenever something isn't known.
nonisolated enum SeededSongHomes {
    /// What happens to a seeded-only song in one era. Only `returned` takes
    /// it out of the era's playlist. Listed in the order they're checked.
    enum Fate: Equatable, Sendable {
        /// It's among this era's own library additions.
        case addedInEra
        /// Caffy saw it played within the era's dates.
        case playedInEra
        /// Its `dateAdded`, or when its seeded play was, isn't known.
        case unknownDate
        /// It was added at most `discoveryWindow` before the seeded play.
        case discovered
        /// It was added long before, and belongs to the era with this id.
        case returned(to: String)
        /// It was added long before, but no other era has it.
        case noHome
    }

    /// The fate of every seeded-only song, by era id and then song id.
    ///
    /// - Parameters:
    ///   - matches: each moment's songs, by moment id.
    ///   - added: the ids of each era's library additions as they will be
    ///     saved, by era id.
    static func fates(
        for drafts: [EraDraft],
        matches: [String: [EraSong]],
        plays: [ListeningEvent],
        library: [LibrarySongSnapshot],
        added: [String: Set<String>],
        now: Date,
        config: EraBuildConfig = .standard
    ) -> [String: [String: Fate]] {
        // The library can hold a song twice. The first copy says when the
        // user found it.
        var firstAdded: [String: Date] = [:]
        for snapshot in library {
            guard let date = snapshot.dateAdded else { continue }
            let id = snapshot.song.id
            firstAdded[id] = min(firstAdded[id] ?? date, date)
        }
        var seeded: [String: [DateInterval]] = [:]
        var observed: [String: [DateInterval]] = [:]
        for play in plays {
            if play.isSeeded {
                seeded[play.song.id, default: []].append(play.interval)
            } else {
                observed[play.song.id, default: []].append(play.interval)
            }
        }
        // Oldest first, so a song in two eras' additions always goes to the
        // same one.
        let homes = drafts.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.map(\.id)

        var result: [String: [String: Fate]] = [:]
        for draft in drafts {
            let dates = DateInterval(start: draft.start, end: max(draft.start, draft.end ?? now))
            // A play near the era's first or last moment can fall just outside.
            let nearby = DateInterval(start: dates.start.addingTimeInterval(-day), end: dates.end.addingTimeInterval(day))
            let evidence = EraPlaylist.nearEvidence(momentSongs: draft.momentIDs.map { matches[$0] ?? [] })

            var fates: [String: Fate] = [:]
            for (id, near) in evidence where near.isSeededOnly {
                fates[id] = fate(
                    of: id, in: draft.id, homes: homes, added: added,
                    wasPlayedInEra: (observed[id] ?? []).contains { $0.intersects(dates) },
                    firstAdded: firstAdded[id],
                    seededPlay: (seeded[id] ?? []).filter { $0.intersects(nearby) }.map(\.start).min(),
                    config: config
                )
            }
            result[draft.id] = fates
        }
        return result
    }

    private static let day: TimeInterval = 24 * 60 * 60

    private static func fate(
        of id: String,
        in eraID: String,
        homes: [String],
        added: [String: Set<String>],
        wasPlayedInEra: Bool,
        firstAdded: Date?,
        seededPlay: Date?,
        config: EraBuildConfig
    ) -> Fate {
        if added[eraID]?.contains(id) == true { return .addedInEra }
        if wasPlayedInEra { return .playedInEra }
        guard let firstAdded, let seededPlay else { return .unknownDate }
        if seededPlay.timeIntervalSince(firstAdded) <= config.discoveryWindow { return .discovered }
        guard let home = homes.first(where: { $0 != eraID && added[$0]?.contains(id) == true }) else { return .noHome }
        return .returned(to: home)
    }

    /// The songs each era's playlist leaves out, by era id.
    static func returned(_ fates: [String: [String: Fate]]) -> [String: Set<String>] {
        fates.mapValues { fates in
            Set(fates.compactMap { id, fate in
                if case .returned = fate { id } else { nil }
            })
        }
    }
}
