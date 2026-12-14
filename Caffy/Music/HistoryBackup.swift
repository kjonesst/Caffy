import Foundation

/// A copy of the recorded listening history, saved to the user's iCloud
/// Drive so a new install can get it back (see `HistoryBackupStore`).
///
/// Only plays are kept. What the recorder last saw of each library song
/// (`LibrarySongState`) belongs to one device's library, whose ids differ on
/// another, so a restored install starts its own baseline instead.
nonisolated struct HistoryBackup: Codable, Equatable, Sendable {
    /// Bumped if the format changes in a way old versions can't read.
    static let currentVersion = 1

    /// One recorded play, as `RecordedPlay` keeps it.
    struct Play: Codable, Hashable, Sendable {
        let song: Song
        let start: Date
        let end: Date
        let isEstimated: Bool
        let isMatchable: Bool
        let isSeeded: Bool
        let recordedAt: Date

        /// Two plays of the same song starting in the same second are the
        /// same play.
        var key: Key { Key(songID: song.id, second: Int(start.timeIntervalSince1970.rounded(.down))) }
    }

    struct Key: Hashable, Sendable {
        let songID: String
        let second: Int
    }

    var version = Self.currentVersion
    /// The install that wrote it (see `HistoryBackupStore.installID`).
    let installID: String
    let createdAt: Date
    /// When that install began recording.
    let recordingSince: Date?
    let plays: [Play]

    /// Plays Caffy saw happen, not seeded last-played dates.
    var observedPlays: Int { plays.count { !$0.isSeeded } }

    /// The span of the observed plays, for describing a backup.
    var observedSpan: DateInterval? {
        let starts = plays.filter { !$0.isSeeded }.map(\.start)
        guard let first = starts.min(), let last = starts.max() else { return nil }
        return DateInterval(start: first, end: last)
    }

    // MARK: - Restoring

    /// What restoring `incoming` into a history holding `existing` changes.
    struct Merge: Equatable, Sendable {
        /// Plays to add.
        var insert: [Play] = []
        /// Existing seeded plays the backup saw happen: they become observed.
        var unseed: Set<Key> = []

        var isEmpty: Bool { insert.isEmpty && unseed.isEmpty }
    }

    /// Adds the backup's plays the history doesn't have. A play already
    /// there isn't added again. When the history only has a play as seeded
    /// (a new install's first read) and the backup saw it happen, the
    /// history's copy is marked observed instead.
    static func merge(existing: [Play], incoming: [Play]) -> Merge {
        var byKey: [Key: Play] = [:]
        for play in existing { byKey[play.key] = play }
        var merge = Merge()
        var added: Set<Key> = []
        for play in incoming {
            let key = play.key
            if let local = byKey[key] {
                if local.isSeeded && !play.isSeeded { merge.unseed.insert(key) }
            } else if added.insert(key).inserted {
                merge.insert.append(play)
            }
        }
        return merge
    }
}

nonisolated extension HistoryBackup.Play {
    init(_ play: RecordedPlay) {
        self.init(
            song: play.song, start: play.start, end: play.end, isEstimated: play.isEstimated,
            isMatchable: play.isMatchable, isSeeded: play.isSeeded, recordedAt: play.recordedAt
        )
    }

    /// A `RecordedPlay` to insert.
    var recorded: RecordedPlay {
        let event = ListeningEvent(
            song: song, interval: DateInterval(start: start, end: max(start, end)),
            isEstimated: isEstimated, isMatchable: isMatchable, isSeeded: isSeeded
        )
        return RecordedPlay(event, recordedAt: recordedAt)
    }
}
