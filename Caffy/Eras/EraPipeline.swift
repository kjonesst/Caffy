import Foundation

/// An era as it was saved when it froze. Its words and colours never change,
/// except that its title gets its places once they've been looked up, and is
/// written again once when the way titles are written changes.
nonisolated struct FrozenEra: Equatable, Sendable {
    let draft: EraDraft
    let content: EraContent
    let palette: EraPalette
    /// The ids of its saved library additions. Once it has some, they're
    /// fixed.
    var addedSongIDs: Set<String> = []
    /// Whether its title was written before all its places had been looked
    /// up. `nil` for an era saved before this was kept.
    var hasUnknownPlaces: Bool? = false
}

/// One finished era: its moments, words, colours and library additions.
nonisolated struct BuiltEra: Equatable, Sendable {
    let draft: EraDraft
    let content: EraContent
    let palette: EraPalette
    /// Frozen eras are never re-cut, renamed or recoloured again.
    let isFrozen: Bool
    /// Songs added to the library during this era, best first. Whether a
    /// frozen era takes them is `EraStore`'s call.
    var addedSongs: [EraSong] = []
    /// Songs played near the era's moments that its playlist leaves out,
    /// because they belong to the era they were added in (see
    /// `SeededSongHomes`).
    var returnedSongIDs: Set<String> = []
    /// The title may be missing places that haven't been looked up yet (see
    /// `UnnamedEra`).
    var hasUnknownPlaces = false
}

/// Everything the pipeline works out from a library.
nonisolated struct EraPipelineResult: Equatable, Sendable {
    /// Oldest first.
    let eras: [BuiltEra]
    /// The songs for each moment, keyed by moment id, strongest first.
    ///
    /// Moments from before any listening data are left out, so they're
    /// saved as never matched (`nil`) rather than matched with nothing (`[]`).
    let matches: [String: [EraSong]]
    /// The eras whose places still have to be looked up, oldest first.
    var unnamed: [UnnamedEra] = []
    /// What the titles were written from, to write them again once `unnamed`
    /// eras have their places.
    var titles = EraTitles()

    /// `matches` without evidence or weights.
    var songs: [String: [Song]] {
        matches.mapValues { $0.map(\.song) }
    }

    /// An era's playlist as `Era.songs` will build it once saved.
    func playlist(for era: BuiltEra, config: EraBuildConfig = .standard) -> [EraSong] {
        // Newest moment first, like `Era.momentsNewestFirst`.
        let momentSongs = era.draft.momentIDs.reversed().map { matches[$0] ?? [] }
        return EraPlaylist.build(
            momentSongs: momentSongs,
            added: era.addedSongs,
            includeLoose: config.includeLoosePlaysInEraPlaylist,
            returned: era.returnedSongIDs
        )
    }
}

/// Runs every stage, from moments, plays and the music library to finished
/// eras: match → home → segment → library additions → seeded songs' homes →
/// palette → title.
///
/// Apart from the place names and photo colours it asks for (in a fixed
/// order), this is a pure function of its input. It only uses place names that
/// are already known, so it never waits for the network; eras with places still
/// to look up are listed in the result (`EraPipelineResult.unnamed`).
nonisolated struct EraPipeline: Sendable {
    let namer: any PlaceNamer
    let sampler: any ColorSampler
    var config: EraBuildConfig = .standard

    /// `@concurrent` so the work happens off the main actor even when called
    /// from it (this project runs plain `async` functions on the caller's actor).
    ///
    /// `retitlesFrozen` writes the titles of `frozen` eras again too, and
    /// nothing else about them.
    @concurrent
    func run(
        moments: [PhotoMoment],
        plays: [ListeningEvent],
        library: [LibrarySongSnapshot] = [],
        frozen: [FrozenEra] = [],
        retitlesFrozen: Bool = false,
        now: Date,
        calendar: Calendar
    ) async -> EraPipelineResult {
        let build = EraBuilder.build(
            moments: moments, plays: plays, frozen: frozen.map(\.draft),
            now: now, calendar: calendar, config: config
        )
        let matched = MusicMatcher.match(moments, with: plays, calendar: calendar, config: config)
        let matches = Self.matches(matched, plays: plays, calendar: calendar)

        let windows = build.drafts.map {
            LibraryAdditions.EraWindow(id: $0.id, start: $0.start, end: $0.end ?? now, isTrip: $0.kind == .trip)
        }
        let additions = LibraryAdditions.candidates(eras: windows, library: library, calendar: calendar, config: config)
            .mapValues { $0.map { EraSong(song: $0.snapshot.song, evidence: .libraryAdded, score: $0.score) } }

        let saved = Dictionary(frozen.map { ($0.draft.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The additions each era will have once saved: a frozen era keeps the
        // ones it has (see `EraStore.save`).
        var addedIDs = additions.mapValues { Set($0.map(\.song.id)) }
        for era in frozen where !era.addedSongIDs.isEmpty {
            addedIDs[era.draft.id] = era.addedSongIDs
        }
        let returned = SeededSongHomes.returned(SeededSongHomes.fates(
            for: build.drafts, matches: matches, plays: plays, library: library,
            added: addedIDs, now: now, config: config
        ))
        // Eras without saved words and colours. Ones that only froze just
        // now are included: they get their final words and colours here.
        let open = build.drafts.filter { saved[$0.id] == nil }

        // Frozen eras that froze before their places were looked up still
        // need them. (`nil`: saved before that was kept, so it's worked out.)
        let toName = build.drafts.filter { retitlesFrozen || saved[$0.id]?.hasUnknownPlaces != false }
        let places = await EraFacts.knownPlaces(for: toName, moments: moments, home: build.home, namer: namer)
        // Facts for every era, so the first open one can compare its music
        // with the frozen era before it.
        let facts = EraFacts.make(
            for: build.drafts, moments: moments, plays: plays, library: library,
            home: build.home, names: places.names, now: now, calendar: calendar, config: config
        )
        let factsByID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        let lastSavedPalette = open.first.flatMap { first in
            build.drafts
                .filter { saved[$0.id] != nil && ($0.start, $0.id) < (first.start, first.id) }
                .last
                .flatMap { saved[$0.id]?.palette }
        }
        let palettes = await PaletteBuilder.palettes(
            for: open, moments: moments, sampler: sampler, after: lastSavedPalette, config: config
        )
        let narrator = TemplateNarrator(calendar: calendar, now: now, config: config)
        let momentsByID = Dictionary(moments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var unnamed: [UnnamedEra] = []
        var titles = EraTitles()
        for draft in build.drafts {
            let facts = factsByID[draft.id]!
            let saved = saved[draft.id]
            let canRename = saved.map { retitlesFrozen || Self.canRename($0, facts: facts, narrator: narrator) } ?? true
            var hasUnknownPlaces = false
            if canRename {
                let clusters = EraFacts.placeClusters(of: draft, byID: momentsByID, home: build.home)
                let homeCluster = EraFacts.homeCluster(ofTrip: draft, to: clusters, home: build.home)
                hasUnknownPlaces = (clusters + [homeCluster].compactMap { $0 }).contains(where: places.unknown.contains)
                if hasUnknownPlaces {
                    unnamed.append(UnnamedEra(
                        id: draft.id, places: clusters.map { build.home.clusters[$0].centre },
                        home: homeCluster.map { build.home.clusters[$0].centre }
                    ))
                }
            }
            // A frozen era keeps its title until there are places to put in
            // it, or, when all titles are written again, none left to find.
            if let saved, !canRename || (facts.placeNames.isEmpty && (hasUnknownPlaces || !retitlesFrozen)) {
                titles.add(.init(facts: facts, title: saved.content.title, isSettled: true))
            } else {
                titles.add(.init(facts: facts, title: narrator.title(for: facts), isSettled: false))
            }
        }

        let titleByID = titles.unique(narrator: narrator)
        let unnamedIDs = Set(unnamed.map(\.id))
        let eras = build.drafts.map { draft in
            let facts = factsByID[draft.id]!
            let saved = saved[draft.id]
            return BuiltEra(
                draft: draft,
                content: EraContent(
                    title: titleByID[draft.id]!,
                    summary: saved?.content.summary ?? narrator.summary(for: facts),
                    whenLabel: saved?.content.whenLabel ?? narrator.whenLabel(for: facts)
                ),
                palette: saved?.palette ?? palettes[draft.id]!,
                isFrozen: saved != nil || build.frozenIDs.contains(draft.id),
                addedSongs: additions[draft.id] ?? [],
                returnedSongIDs: returned[draft.id] ?? [],
                hasUnknownPlaces: unnamedIDs.contains(draft.id)
            )
        }
        return EraPipelineResult(eras: eras, matches: matches, unnamed: unnamed, titles: titles)
    }

    /// Whether a frozen era's title may still change, because it was written
    /// before its places had been looked up.
    ///
    /// For an era saved before that was kept, the title itself says: it's the
    /// one the narrator writes without any places. If the places were in fact
    /// known back then, writing it again gives the same title.
    private static func canRename(_ era: FrozenEra, facts: EraFacts, narrator: TemplateNarrator) -> Bool {
        if let hasUnknownPlaces = era.hasUnknownPlaces { return hasUnknownPlaces }
        var placeless = facts
        placeless.placeNames = []
        return era.content.title == narrator.title(for: placeless)
    }

    /// Each moment's songs with their evidence, keyed by moment id. Moments
    /// with no songs, on a day before the first play, are left out: no
    /// listening data reaches them yet.
    static func matches(_ matched: [MatchedMoment], plays: [ListeningEvent], calendar: Calendar) -> [String: [EraSong]] {
        let firstDay = plays.map(\.interval.start).min().map { calendar.startOfDay(for: $0) }
        var result: [String: [EraSong]] = [:]
        for moment in matched where result[moment.id] == nil {
            let reached = firstDay.map { calendar.startOfDay(for: moment.moment.start) >= $0 } ?? false
            guard !moment.songs.isEmpty || reached else { continue }
            result[moment.id] = moment.songs.map {
                EraSong(
                    song: $0.song, evidence: $0.isLoose ? .loosePlay : .nearPlay, score: $0.score,
                    hasObservedPlay: $0.observedPlayCount > 0
                )
            }
        }
        return result
    }
}

nonisolated extension BuiltEra {
    /// This era as it should be saved once frozen.
    var frozen: FrozenEra {
        FrozenEra(draft: draft, content: content, palette: palette, addedSongIDs: Set(addedSongs.map(\.song.id)), hasUnknownPlaces: hasUnknownPlaces)
    }
}
