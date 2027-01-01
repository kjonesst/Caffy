import Foundation
import SwiftData

/// Saves the era pipeline's results into SwiftData, and loads frozen eras
/// back for the next run.
///
/// This is the only part of the era code that knows about SwiftData. The
/// pipeline works on plain values; this copies them into `Era`, `Moment` and
/// `CaffyPlaylist`, keeping existing objects wherever it can so playlists
/// and anything else attached to an era survive each sync.
///
/// It works in whichever context it's given. A sync uses one of its own, off
/// the main actor, and then repeats the changes in the app's (see `EraChanges`).
nonisolated struct EraStore {
    let context: ModelContext

    /// Every saved frozen era, oldest first, ready to pass to `EraPipeline.run`.
    func frozenEras() throws -> [FrozenEra] {
        let eras = try context.fetch(FetchDescriptor<Era>(predicate: #Predicate { $0.isFrozen }))
        return eras
            .compactMap(\.frozen)
            .sorted { ($0.draft.start, $0.draft.id) < ($1.draft.start, $1.draft.id) }
    }

    /// Makes the database match `result`, and saves.
    func save(_ result: EraPipelineResult, moments: [PhotoMoment], now: Date) throws {
        try update(to: result, moments: moments, now: now)
        try context.save()
    }

    /// Makes the context's objects match `result`, without saving.
    ///
    /// - Moments are matched by `momentID` and updated in place. Moments in
    ///   eras that were already frozen keep their songs, unless they were
    ///   never matched (`nil`).
    /// - An era that was already frozen takes its library additions once,
    ///   while it has none, and keeps them after that: `dateAdded` doesn't
    ///   change, so they're as stable as the rest of a frozen era.
    /// - Eras are matched by `eraID`, or else by sharing the most moments, so
    ///   an era whose first photo changed keeps its object and playlist.
    /// - Eras and moments that are no longer in the result are deleted,
    ///   including sample data from before the pipeline ran.
    /// - A playlist's `lastUpdated` moves to `now` only when its songs change.
    ///
    /// Telling whether songs changed means building the era's playlist before
    /// and after, which is the slowest part of a save (it reads every
    /// moment's songs). So it's only done for eras whose songs could change
    /// (see `songsMayChange`): in a long library most eras are frozen, and
    /// their songs stay as they are.
    func update(to result: EraPipelineResult, moments: [PhotoMoment], now: Date) throws {
        let storedEras = try context.fetch(FetchDescriptor<Era>())
        let storedMoments = try context.fetch(FetchDescriptor<Moment>())

        // Remember each era's moments before anything moves.
        var momentIDsBefore: [PersistentIdentifier: Set<String>] = [:]
        for era in storedEras {
            momentIDsBefore[era.persistentModelID] = Set(era.moments.compactMap(\.momentID))
        }
        let lockedEraIDs = Set(storedEras.filter(\.isFrozen).compactMap(\.eraID))

        // Which stored era each built era reuses, if any. Worked out before
        // anything changes, exactly as it would be while saving.
        var unmatched = storedEras.sorted { ($0.startDate, $0.eraID ?? "") < ($1.startDate, $1.eraID ?? "") }
        let reused: [Era?] = result.eras.map { built in
            matchIndex(for: built.draft, in: unmatched, momentIDsBefore: momentIDsBefore).map { unmatched.remove(at: $0) }
        }

        // The songs before, for the eras whose songs could change.
        let storedByMomentID = Dictionary(
            storedMoments.compactMap { moment in moment.momentID.map { ($0, moment) } },
            uniquingKeysWith: { first, _ in first }
        )
        var songIDsBefore: [PersistentIdentifier: Set<String>] = [:]
        for (built, era) in zip(result.eras, reused) {
            guard let era else { continue }
            let mayChange = Self.songsMayChange(
                era, to: built, lockedEraIDs: lockedEraIDs,
                momentIDsBefore: momentIDsBefore[era.persistentModelID], storedMoments: storedByMomentID
            )
            if mayChange {
                songIDsBefore[era.persistentModelID] = Set(era.songs.map(\.id))
            }
        }

        let moments = saveMoments(result, moments: moments, stored: storedMoments, lockedEraIDs: lockedEraIDs)

        var saved: [(era: Era, built: BuiltEra, isNew: Bool)] = []
        for (built, reusedEra) in zip(result.eras, reused) {
            let era: Era
            if let reusedEra {
                era = reusedEra
            } else {
                era = Era(title: "", whenLabel: "", summary: "", startDate: built.draft.start, palette: built.palette)
                context.insert(era)
            }
            era.update(from: built)
            let isLocked = era.eraID.map(lockedEraIDs.contains) ?? false
            if !isLocked {
                era.assign(built.addedSongs, to: \.addedSongs)
            } else if (era.addedSongs ?? []).isEmpty && !built.addedSongs.isEmpty {
                era.addedSongs = built.addedSongs
            }
            for id in built.draft.momentIDs {
                // Set only when it moves, like `assign`, so an unchanged
                // moment isn't saved again.
                if let moment = moments[id], moment.era !== era {
                    moment.era = era
                }
            }
            saved.append((era, built, reusedEra == nil))
        }

        // Only once every moment is in its era: when an era splits, the older
        // half has the newer one's moments until the newer one takes them.
        for (era, built, isNew) in saved {
            // The songs now, built only where they could have changed, or
            // where they were never counted (eras saved before `genreCounts`,
            // `songCount`, `cardSongs` or `cardPhotos` was kept). Counting
            // them here, off the main actor, means Home and Library rarely
            // build playlists to draw the river or the cards, or to hide eras
            // with no songs.
            let before = songIDsBefore[era.persistentModelID]
            var songsNow: [EraSong]?
            let isUncounted = era.genreCounts == nil || era.songCount == nil
                || era.cardSongs == nil || era.cardPhotos == nil
            if isNew || before != nil || isUncounted {
                let songs = era.songs
                songsNow = songs
                era.saveCounts(of: songs)
            }
            // Cheap, so done every time: any photo can come, go or move.
            era.assign(era.newestPhotos, to: \.cardPhotos)

            if let playlist = era.playlist {
                playlist.assign(built.content.playlistName, to: \.name)
                // No "before" means its songs couldn't have changed.
                if let before, let songsNow, Set(songsNow.map(\.id)) != before {
                    playlist.lastUpdated = now
                }
            } else {
                era.playlist = CaffyPlaylist(name: built.content.playlistName, lastUpdated: now)
            }
        }

        for era in unmatched {
            // Moments that moved to another era must not go with this one.
            era.moments.removeAll { $0.momentID.map { moments[$0] != nil } ?? false }
            context.delete(era)
        }
    }

    /// Saves what looking up one era's places gave: the titles that changed,
    /// by era id, and whether the era `eraID` still has places to look up.
    /// Another era's title can change too, to stay different from this one.
    /// Saves only when something changed.
    func rename(_ titles: [String: String], named eraID: String, hasUnknownPlaces: Bool) throws {
        let ids: [String?] = titles.keys.map { $0 } + [eraID]
        for era in try context.fetch(FetchDescriptor<Era>(predicate: #Predicate { ids.contains($0.eraID) })) {
            if era.eraID == eraID {
                era.assign(hasUnknownPlaces, to: \.hasUnknownPlaces)
            }
            if let title = era.eraID.flatMap({ titles[$0] }) {
                era.assign(title, to: \.title)
                era.playlist?.assign(EraContent.playlistName(title: title, whenLabel: era.whenLabel), to: \.name)
            }
        }
        if context.hasChanges { try context.save() }
    }

    /// Updates, adds and deletes moments to match the result. Returns the
    /// moments that belong to an era, by `momentID`.
    private func saveMoments(
        _ result: EraPipelineResult,
        moments: [PhotoMoment],
        stored: [Moment],
        lockedEraIDs: Set<String>
    ) -> [String: Moment] {
        var eraOfMoment: [String: String] = [:]
        for era in result.eras {
            for id in era.draft.momentIDs { eraOfMoment[id] = era.draft.id }
        }

        var existing: [String: Moment] = [:]
        for moment in stored {
            if let id = moment.momentID, existing[id] == nil, eraOfMoment[id] != nil {
                existing[id] = moment
            } else if moment.momentID != nil {
                // Gone from the library or no longer in any era (or a duplicate).
                context.delete(moment)
            }
            // Moments without an id are sample data; they go with their era.
        }

        var saved: [String: Moment] = [:]
        for photo in moments.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            guard let eraID = eraOfMoment[photo.id], saved[photo.id] == nil else { continue }
            let matches = result.matches[photo.id]
            if let moment = existing[photo.id] {
                moment.update(from: photo)
                // A frozen era's songs stay as they are, except that a moment
                // never matched may still get some: it may have frozen before
                // its listening was recorded (or before listening was
                // connected at all), and would otherwise stay empty for good.
                if !lockedEraIDs.contains(eraID) || moment.songs == nil {
                    moment.setMatches(matches)
                } else {
                    moment.backfillObserved(from: matches)
                }
                saved[photo.id] = moment
            } else {
                let moment = Moment(date: photo.start, songs: nil)
                moment.setMatches(matches)
                moment.update(from: photo)
                context.insert(moment)
                saved[photo.id] = moment
            }
        }
        return saved
    }

    // MARK: - One-off fixes

    /// The `UserDefaults` key recording that frozen eras have been given
    /// titles in the current style, with no two the same. They're written
    /// once, by the first sync that doesn't find it (see `LibrarySync`).
    /// A new key writes them once more: this one is from when titles began to
    /// name only places the photos on the card show (see `EraPreview`).
    static let retitledFrozenErasKey = "didRetitleFrozenEras3"

    /// The same, for one-day eras only, which used to be "One day in March".
    /// A new key writes them once more, for when the wording rules change.
    static let retitledFrozenDaysKey = "didRetitleFrozenDays2"

    /// The same, for the other home eras, when their titles began to use their
    /// playlists (see `SeasonFacts`). This key is from when they stopped
    /// repeating where home is.
    static let retitledFrozenSeasonsKey = "didRetitleFrozenSeasons3"

    /// The same, for eras that were told apart by a date ("Spring at home
    /// 2025") before `EraTitles` found them another title instead.
    static let retitledFrozenDatedKey = "didRetitleFrozenDated"

    /// The `UserDefaults` key (shared with `@AppStorage`) recording that
    /// `resetEmptyFrozenMomentSongs()` has run.
    static let resetEmptyFrozenMomentSongsKey = "didResetEmptyFrozenMomentSongs"

    /// Before moment songs could be `nil`, a moment that froze before any
    /// listening was recorded was saved with `[]`, which now means "matched,
    /// nothing found", so it would never get songs. This sets those back to
    /// `nil`, once: afterwards `[]` means what it says.
    func resetEmptyFrozenMomentSongsOnce(defaults: UserDefaults) throws {
        guard !defaults.bool(forKey: Self.resetEmptyFrozenMomentSongsKey) else { return }
        try resetEmptyFrozenMomentSongs()
        defaults.set(true, forKey: Self.resetEmptyFrozenMomentSongsKey)
    }

    /// Sets every frozen moment with empty songs back to never matched.
    /// Returns how many changed.
    @discardableResult
    func resetEmptyFrozenMomentSongs() throws -> Int {
        let eras = try context.fetch(FetchDescriptor<Era>(predicate: #Predicate { $0.isFrozen }))
        var reset = 0
        for moment in eras.flatMap(\.moments) where moment.songs?.isEmpty == true {
            moment.setMatches(nil)
            reset += 1
        }
        if reset > 0 { try context.save() }
        return reset
    }

    /// Whether `era`'s playlist could have different songs once it's updated
    /// to `built`. Cheap: it builds no playlists, only compares what they're
    /// built from.
    ///
    /// An open era always could. A frozen era's songs only change in the few
    /// ways `save` allows: moments joining or leaving it, its library
    /// additions arriving (once), a change in which songs went back to their
    /// own era, or a moment that was never matched, or whose plays weren't
    /// yet told apart, being filled in. Both of those last leave
    /// `songObserved` empty.
    static func songsMayChange(
        _ era: Era,
        to built: BuiltEra,
        lockedEraIDs: Set<String>,
        momentIDsBefore: Set<String>?,
        storedMoments: [String: Moment]
    ) -> Bool {
        guard lockedEraIDs.contains(built.draft.id) else { return true }
        if Set(built.draft.momentIDs) != momentIDsBefore { return true }
        if (era.addedSongs ?? []).isEmpty && !built.addedSongs.isEmpty { return true }
        if era.returnedSongIDs != built.returnedSongIDs.sorted() { return true }
        return built.draft.momentIDs.contains { storedMoments[$0]?.songObserved == nil }
    }

    /// The stored era to reuse for `draft`: the one with the same id, or else
    /// the one sharing the most moments (earliest first on a tie).
    private func matchIndex(
        for draft: EraDraft,
        in candidates: [Era],
        momentIDsBefore: [PersistentIdentifier: Set<String>]
    ) -> Int? {
        if let index = candidates.firstIndex(where: { $0.eraID == draft.id }) {
            return index
        }
        let wanted = Set(draft.momentIDs)
        var best: (index: Int, overlap: Int)?
        for (index, era) in candidates.enumerated() {
            let overlap = momentIDsBefore[era.persistentModelID]?.intersection(wanted).count ?? 0
            if overlap > (best?.overlap ?? 0) {
                best = (index, overlap)
            }
        }
        return best?.index
    }
}
