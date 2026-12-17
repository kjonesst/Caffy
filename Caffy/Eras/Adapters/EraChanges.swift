import Foundation
import SwiftData

/// What a sync changes in the database, as plain values.
///
/// Comparing a whole library with what's saved takes a moment (it reads every
/// moment's songs), so `prepare` does that off the main actor, in a context of
/// its own. Usually little or nothing turns out to be different, and `apply`
/// makes just those changes in the app's context, on the main actor.
///
/// The changes aren't simply saved from the background context. The app's
/// context doesn't reliably pick them up: objects it already holds can keep
/// their old songs, deleted ones still look alive (see `isLive`), and a
/// playlist link saved at the same moment is silently lost. New eras are the
/// exception, because the app's context holds nothing of them yet.
nonisolated struct EraChanges: Sendable {
    struct EraChange: Sendable {
        let id: PersistentIdentifier
        let isNew: Bool
        let values: Era.Values
        let playlistName: String?
        let playlistUpdated: Date?
    }

    struct MomentChange: Sendable {
        let id: PersistentIdentifier
        let isNew: Bool
        let values: Moment.Values
        let eraID: PersistentIdentifier?
    }

    private(set) var eras: [EraChange] = []
    private(set) var moments: [MomentChange] = []
    private(set) var deletedEras: Set<PersistentIdentifier> = []
    private(set) var deletedMoments: Set<PersistentIdentifier> = []

    var isEmpty: Bool { eras.isEmpty && moments.isEmpty && deletedEras.isEmpty && deletedMoments.isEmpty }

    /// Whether this only adds eras with moments of their own, as a first sync
    /// does, and touches nothing that was saved before.
    private var onlyAddsEras: Bool {
        let newEras = Set(eras.filter(\.isNew).map(\.id))
        return !isEmpty && deletedEras.isEmpty && deletedMoments.isEmpty && newEras.count == eras.count
            && moments.allSatisfy { $0.isNew && ($0.eraID.map(newEras.contains) ?? false) }
    }

    enum ApplyError: Error {
        /// Something that should change is no longer in the app's context.
        case missingObjects
    }

    // MARK: - Finding them

    /// Works out what `result` changes, off the main actor. Saves it there
    /// and then if it only adds eras; otherwise `apply` has to.
    @concurrent
    static func prepare(
        _ result: EraPipelineResult,
        moments: [PhotoMoment],
        now: Date,
        container: ModelContainer
    ) async throws -> EraChanges {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        try EraStore(context: context).update(to: result, moments: moments, now: now)
        let changes = EraChanges(in: context)
        if changes.onlyAddsEras {
            try context.save()
            return EraChanges()
        }
        return changes
    }

    private init() {}

    /// Everything changed in `context` and not yet saved.
    private init(in context: ModelContext) {
        let deleted = context.deletedModelsArray
        deletedEras = Set(deleted.compactMap { ($0 as? Era)?.persistentModelID })
        deletedMoments = Set(deleted.compactMap { ($0 as? Moment)?.persistentModelID })

        let inserted = context.insertedModelsArray
        let newIDs = Set(inserted.map(\.persistentModelID))
        var seen = deletedEras.union(deletedMoments)
        for model in inserted + context.changedModelsArray {
            if let moment = model as? Moment, seen.insert(moment.persistentModelID).inserted {
                moments.append(MomentChange(
                    id: moment.persistentModelID, isNew: newIDs.contains(moment.persistentModelID),
                    values: Moment.Values(moment), eraID: moment.era?.persistentModelID
                ))
            }
            // A playlist is changed along with its era.
            if let era = model as? Era ?? (model as? CaffyPlaylist)?.era, seen.insert(era.persistentModelID).inserted {
                eras.append(EraChange(
                    id: era.persistentModelID, isNew: newIDs.contains(era.persistentModelID), values: Era.Values(era),
                    playlistName: era.playlist?.name, playlistUpdated: era.playlist?.lastUpdated
                ))
            }
        }
    }

    // MARK: - Making them

    /// Makes the changes in the app's context, and saves. Throws, with nothing
    /// saved, if something to change has gone since.
    @MainActor
    func apply(to context: ModelContext) throws {
        guard !isEmpty else { return }
        // New moments can join eras that don't change otherwise.
        let eraIDs = Set(eras.filter { !$0.isNew }.map(\.id)).union(deletedEras)
            .union(moments.compactMap(\.eraID)).subtracting(eras.filter(\.isNew).map(\.id))
        let momentIDs = Set(moments.filter { !$0.isNew }.map(\.id)).union(deletedMoments)
        var erasByID = Dictionary(uniqueKeysWithValues: try context.fetch(
            FetchDescriptor<Era>(predicate: #Predicate { eraIDs.contains($0.persistentModelID) })
        ).map { ($0.persistentModelID, $0) })
        let momentsByID = momentIDs.isEmpty ? [:] : Dictionary(uniqueKeysWithValues: try context.fetch(
            FetchDescriptor<Moment>(predicate: #Predicate { momentIDs.contains($0.persistentModelID) })
        ).map { ($0.persistentModelID, $0) })
        guard erasByID.count == eraIDs.count, momentsByID.count == momentIDs.count else { throw ApplyError.missingObjects }

        for change in eras {
            let era: Era
            if let saved = erasByID[change.id] {
                era = saved
                change.values.apply(to: era)
            } else {
                era = change.values.makeEra()
                context.insert(era)
                erasByID[change.id] = era
            }
            // Only what a sync decides: the link to Apple Music is `EraPublisher`'s.
            if let name = change.playlistName, let updated = change.playlistUpdated {
                if let playlist = era.playlist {
                    playlist.assign(name, to: \.name)
                    playlist.assign(updated, to: \.lastUpdated)
                } else {
                    era.playlist = CaffyPlaylist(name: name, lastUpdated: updated)
                }
            }
        }

        for change in moments {
            let moment: Moment
            if let saved = momentsByID[change.id] {
                moment = saved
                change.values.apply(to: moment)
            } else {
                moment = change.values.makeMoment()
                context.insert(moment)
            }
            let era = change.eraID.flatMap { erasByID[$0] }
            if moment.era !== era {
                moment.era = era
            }
        }

        for id in deletedMoments {
            momentsByID[id].map(context.delete)
        }
        let kept = Set(moments.map(\.id))
        for id in deletedEras {
            guard let era = erasByID[id] else { continue }
            // Moments that moved to another era must not go with this one.
            era.moments.removeAll { kept.contains($0.persistentModelID) }
            context.delete(era)
        }
        try context.save()
    }
}
