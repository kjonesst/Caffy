import Foundation

/// One time the user listened to a song.
///
/// Apple Music doesn't give exact play times, so a real history is pieced
/// together from snapshots and some plays are only known to fall somewhere in
/// a window. `interval` covers the play itself when the time is known, and the
/// whole window when it's an estimate (`isEstimated`).
nonisolated struct ListeningEvent: Hashable, Sendable {
    let song: Song
    let interval: DateInterval
    var isEstimated: Bool = false
    /// `false` for an estimated play whose window is too long to say which
    /// moment it belongs to (longer than `EraBuildConfig.maxEstimatedPlayWindow`).
    /// It still counts towards listening totals, but `MusicMatcher` skips it.
    var isMatchable: Bool = true
    /// `true` for a play Caffy didn't see happen: a song's `lastPlayedDate`
    /// from before recording began (the first time the recorder saw the
    /// song), or straight from the library with nothing recorded
    /// (`MediaPlayerListeningSource`). The time is real, so it still matches
    /// moments, but the library keeps only one per song, so it's weaker
    /// evidence than a play Caffy observed. See `PlayHistoryDiff`.
    var isSeeded: Bool = false
}

/// Where Caffy gets the user's listening history from.
///
/// The era pipeline only talks to this protocol, so a fixture or mock source
/// (tests, sample data) and the real ones (`RecordedListeningSource`,
/// `MediaPlayerListeningSource`) are interchangeable.
///
/// `nonisolated` and `Sendable` let the pipeline call it off the main actor.
nonisolated protocol ListeningSource: Sendable {
    /// Every play whose interval overlaps `interval`, in any order.
    ///
    /// `async throws` because a real implementation reads MusicKit and can
    /// fail (no permission, no subscription, and so on).
    func plays(in interval: DateInterval) async throws -> [ListeningEvent]

    /// A number that changes whenever any play does, so a sync can tell that
    /// nothing was played since the last one (see `SyncRecord`). Made from
    /// every play, unless the source has a quicker way.
    func fingerprint() async throws -> UInt64
}

nonisolated extension ListeningSource {
    func fingerprint() async throws -> UInt64 {
        var hasher = StableHasher()
        let plays = try await plays(in: DateInterval(start: .distantPast, end: .distantFuture))
        hasher.combine(plays.count)
        for play in plays {
            hasher.combine(play.song.id)
            hasher.combine(play.song.title)
            hasher.combine(play.song.artist)
            hasher.combine(play.song.genre)
            hasher.combine(play.interval.start)
            hasher.combine(play.interval.end)
            hasher.combine((play.isEstimated ? 1 : 0) + (play.isMatchable ? 2 : 0) + (play.isSeeded ? 4 : 0))
        }
        return hasher.value
    }
}
