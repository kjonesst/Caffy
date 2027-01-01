import Foundation
import SwiftData

/// Puts catalog cover art on the songs Caffy has saved, and remembers it.
///
/// After each sync, `fill(now:)` finds saved songs without art, looks up only
/// the ones not already cached, caches the answers in `CatalogArtwork` as each
/// batch arrives, and then writes the art onto moments' songs and eras'
/// library additions. So a lookup that's cut short (a bad connection, a new
/// sync, the app closing) carries on next time rather than starting over. Before
/// the next save, `cachedURLs(in:)` lets the sync put the same art on the
/// pipeline's songs, so nothing changes needlessly.
///
/// Finding the songs reads every moment, so that happens off the main actor,
/// in a context of its own. Only songs that get art are written, in the app's
/// context and a batch at a time, so a first fill doesn't hold up the screen.
///
/// The context's container must include both stores (`CaffyStore`).
@MainActor
struct ArtworkFiller {
    let context: ModelContext
    let resolver: ArtworkResolver

    /// How many songs are looked up at a time, and how many records are
    /// written before the main actor gets a turn. It's what fits in one catalog
    /// request, so a failed one loses nothing but itself.
    nonisolated static let batchSize = MusicKitCatalog.defaultBatchSize
    /// How many lookups run at once: a first sync can need dozens of them.
    private static let maxConcurrentLookups = 3

    /// Every cached cover, by catalog id. Read off the main actor.
    @concurrent
    static func cachedURLs(in container: ModelContainer) async throws -> [String: URL] {
        try cache(in: ModelContext(container)).compactMapValues(\.url)
    }

    /// What `fill(now:)` did.
    struct Check {
        /// How many songs got art.
        let filled: Int
        /// When filling again could next find any, if no song changes.
        let nextCheck: Date
    }

    /// Looks up missing art and puts it on saved songs.
    ///
    /// If a lookup fails, this keeps and uses what the others found before it
    /// throws. If the task is cancelled, it throws without writing anything
    /// more, so a sync can cancel it and go ahead without waiting.
    @discardableResult
    func fill(now: Date) async throws -> Check {
        var (missing, cache) = try await Self.songsWithoutArt(in: context.container)
        guard !missing.isEmpty else { return Check(filled: 0, nextCheck: .distantFuture) }

        let (fetched, failure) = await lookUp(resolver.idsToFetch(missing, cache: cache, now: now), now: now)
        try Task.checkCancellation()
        cache.merge(fetched) { _, new in new }
        let urls = cache.compactMapValues(\.url)
        // Most syncs change nothing here: the songs still without art are ones
        // the catalog has none for, so there's no need to go through them all.
        let filled = Self.anyCanGetArt(missing, from: urls) ? try await applyToSavedSongs(urls) : 0
        if let failure { throw failure }
        return Check(filled: filled, nextCheck: resolver.nextLookup(for: missing, cache: cache))
    }

    /// Looks up `ids` a few batches at a time, and caches each batch as it
    /// arrives. After a failure no more are started, since the rest would
    /// most likely fail too, but those under way still count. Returns what was
    /// cached, and the first failure.
    private func lookUp(_ ids: [String], now: Date) async -> (found: [String: ArtworkCacheEntry], failure: (any Error)?) {
        let resolver = resolver
        var waiting = Self.batches(of: ids)[...]
        var found: [String: ArtworkCacheEntry] = [:]
        var failure: (any Error)?
        await withTaskGroup(of: Result<[String: ArtworkCacheEntry], any Error>.self) { group in
            func startNext() {
                guard failure == nil, let batch = waiting.popFirst() else { return }
                group.addTask {
                    do { return .success(try await resolver.fetch(batch, now: now)) } catch { return .failure(error) }
                }
            }
            for _ in 0..<Self.maxConcurrentLookups { startNext() }
            while let result = await group.next() {
                do {
                    let batch = try result.get()
                    try Task.checkCancellation()
                    try store(batch)
                    found.merge(batch) { _, new in new }
                } catch {
                    failure = failure ?? error
                }
                startNext()
            }
        }
        return (found, failure)
    }

    /// Whether any of `songs` (all without art) has art in `urls`, so saved
    /// songs need updating.
    nonisolated static func anyCanGetArt(_ songs: [Song], from urls: [String: URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        return songs.contains { song in
            PlaylistSongMatcher.catalogID(of: song).map { urls[$0] != nil } ?? false
        }
    }

    // MARK: - Saved songs

    /// Every saved song without art, and everything cached.
    @concurrent
    private static func songsWithoutArt(in container: ModelContainer) async throws -> ([Song], [String: ArtworkCacheEntry]) {
        let context = ModelContext(container)
        let momentSongs = try context.fetch(FetchDescriptor<Moment>()).flatMap { $0.songs ?? [] }
        // Home's copies too (`cardSongs`): they'd stay without art if a sync
        // stopped `applyToSavedSongs` between the moments and the eras.
        let eraSongs = try context.fetch(FetchDescriptor<Era>()).flatMap { ($0.addedSongs ?? []).map(\.song) + ($0.cardSongs ?? []) }
        let missing = (momentSongs + eraSongs).filter { $0.artworkURL == nil }
        return (missing, missing.isEmpty ? [:] : try cache(in: context))
    }

    /// The saved songs that art changes, by the moment or era they're on.
    private nonisolated struct Updates: Sendable {
        var moments: [PersistentIdentifier: [Song]] = [:]
        var eras: [PersistentIdentifier: [EraSong]] = [:]
        /// The songs Home's cards list (`Era.cardSongs`): copies, so they
        /// aren't counted in `songs`.
        var cards: [PersistentIdentifier: [Song]] = [:]
        /// How many songs get art.
        var songs = 0
    }

    @concurrent
    private static func updates(with urls: [String: URL], in container: ModelContainer) async throws -> Updates {
        let context = ModelContext(container)
        var updates = Updates()
        for moment in try context.fetch(FetchDescriptor<Moment>()) {
            guard let songs = moment.songs else { continue }
            let updated = ArtworkResolver.apply(urls, to: songs)
            guard updated != songs else { continue }
            updates.songs += zip(songs, updated).count { $0.artworkURL != $1.artworkURL }
            updates.moments[moment.persistentModelID] = updated
        }
        for era in try context.fetch(FetchDescriptor<Era>()) {
            if let listed = era.cardSongs {
                let updated = ArtworkResolver.apply(urls, to: listed)
                if updated != listed { updates.cards[era.persistentModelID] = updated }
            }
            guard let added = era.addedSongs else { continue }
            let updated = ArtworkResolver.apply(urls, to: added)
            guard updated != added else { continue }
            updates.songs += zip(added, updated).count { $0.song.artworkURL != $1.song.artworkURL }
            updates.eras[era.persistentModelID] = updated
        }
        return updates
    }

    /// Writes art onto saved songs, only where it changes anything.
    private func applyToSavedSongs(_ urls: [String: URL]) async throws -> Int {
        let updates = try await Self.updates(with: urls, in: context.container)
        for ids in Self.batches(of: Array(updates.moments.keys)) {
            try Task.checkCancellation()
            for moment in try context.fetch(FetchDescriptor<Moment>(predicate: #Predicate { ids.contains($0.persistentModelID) })) {
                if let songs = updates.moments[moment.persistentModelID] { moment.assign(songs, to: \.songs) }
            }
            try context.save()
            await Task.yield()
        }
        for ids in Self.batches(of: Array(Set(updates.eras.keys).union(updates.cards.keys))) {
            try Task.checkCancellation()
            for era in try context.fetch(FetchDescriptor<Era>(predicate: #Predicate { ids.contains($0.persistentModelID) })) {
                if let songs = updates.eras[era.persistentModelID] { era.assign(songs, to: \.addedSongs) }
                if let songs = updates.cards[era.persistentModelID] { era.assign(songs, to: \.cardSongs) }
            }
            try context.save()
            await Task.yield()
        }
        return updates.songs
    }

    private static func batches<Element>(of items: [Element]) -> [[Element]] {
        stride(from: 0, to: items.count, by: batchSize).map { Array(items[$0..<min($0 + batchSize, items.count)]) }
    }

    // MARK: - Cache

    /// Everything cached, by catalog id. `EraPublisher` reads it too, to
    /// know which songs the catalog has without asking again.
    func cache() throws -> [String: ArtworkCacheEntry] {
        try Self.cache(in: context)
    }

    nonisolated private static func cache(in context: ModelContext) throws -> [String: ArtworkCacheEntry] {
        let records = try context.fetch(FetchDescriptor<CatalogArtwork>())
        return Dictionary(records.map { ($0.catalogID, $0.entry) }, uniquingKeysWith: { first, _ in first })
    }

    /// Caches one batch.
    private func store(_ entries: [String: ArtworkCacheEntry]) throws {
        let ids = Array(entries.keys)
        let existing = try context.fetch(FetchDescriptor<CatalogArtwork>(predicate: #Predicate { ids.contains($0.catalogID) }))
        let byID = Dictionary(existing.map { ($0.catalogID, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, entry) in entries {
            if let record = byID[id] {
                record.update(from: entry)
            } else {
                context.insert(CatalogArtwork(catalogID: id, entry: entry))
            }
        }
        do {
            try context.save()
        } catch {
            // Other work goes on in this context before `fill` throws.
            context.rollback()
            throw error
        }
    }
}
