import Foundation

/// An era as it was saved when it froze. Its words and colours never change,
/// except that its title gets its places once they've been looked up, and is
/// written again once when the way titles are written changes. It's also written
/// again if it's the same as an earlier era's.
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
    /// Names suburbs: where a one-day era was spent, and where a season's
    /// photos were mostly taken or the user kept going. `nil` uses `namer`.
    var dayNamer: (any PlaceNamer)? = nil
    /// Says what a one-day era's photos show. `nil` leaves that out.
    var classifier: (any SceneClassifier)? = nil

    /// The one that names the suburbs of one-day eras and seasons.
    var placeNamerForDays: any PlaceNamer { dayNamer ?? namer }

    /// `@concurrent` so the work happens off the main actor even when called
    /// from it (this project runs plain `async` functions on the caller's actor).
    ///
    /// `retitlesFrozen` writes the titles of `frozen` eras again too, and
    /// nothing else about them. `retitlesFrozenDays` does so for one-day eras,
    /// `retitlesFrozenSeasons` for the other home eras, and
    /// `retitlesFrozenDated` for eras that were told apart by a date.
    @concurrent
    func run(
        moments: [PhotoMoment],
        plays: [ListeningEvent],
        library: [LibrarySongSnapshot] = [],
        frozen: [FrozenEra] = [],
        retitlesFrozen: Bool = false,
        retitlesFrozenDays: Bool = false,
        retitlesFrozenSeasons: Bool = false,
        retitlesFrozenDated: Bool = false,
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

        let momentsByID = Dictionary(moments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // One-day eras are titled from the day itself.
        let oneDay = build.drafts.filter { DayFacts.isOneDay($0, byID: momentsByID, calendar: calendar) }
        let oneDayIDs = Set(oneDay.map(\.id))
        // The others are titled from what stands out in their playlists.
        let seasons = build.drafts.filter { $0.kind == .home && !oneDayIDs.contains($0.id) }
        let seasonIDs = Set(seasons.map(\.id))
        // Frozen titles that were never good enough to keep: another era's, or
        // told apart only by a date.
        var clashing = EraTitles.laterDuplicates(in: frozen)
        if retitlesFrozenDated {
            for era in frozen {
                let last = era.draft.momentIDs.last.flatMap { momentsByID[$0]?.end } ?? era.draft.end ?? era.draft.start
                if EraTitles.isDated(era.content.title, from: era.draft.start, to: last, calendar: calendar) { clashing.insert(era.draft.id) }
            }
        }
        func rewritesTitle(_ id: String) -> Bool {
            retitlesFrozen || clashing.contains(id) || (retitlesFrozenDays && oneDayIDs.contains(id)) || (retitlesFrozenSeasons && seasonIDs.contains(id))
        }
        func needsTitle(_ draft: EraDraft) -> Bool {
            saved[draft.id] == nil || rewritesTitle(draft.id) || saved[draft.id]?.hasUnknownPlaces == true
        }
        let daysToTitle = oneDay.filter(needsTitle)
        let seasonsToTitle = seasons.filter(needsTitle)
        let tripBefore = Dictionary(uniqueKeysWithValues: daysToTitle.compactMap { day in
            DayFacts.tripBefore(day, in: build.drafts, config: config).map { (day.id, $0) }
        })

        // Frozen eras that froze before their places were looked up still
        // need them. (`nil`: saved before that was kept, so it's worked out.)
        let toName = build.drafts.filter { rewritesTitle($0.id) || saved[$0.id]?.hasUnknownPlaces != false }
        let places = await EraFacts.knownPlaces(for: toName, moments: moments, home: build.home, namer: namer)
        // Facts for every era, so the first open one can compare its music
        // with the frozen era before it.
        let facts = EraFacts.make(
            for: build.drafts, moments: moments, plays: plays, library: library,
            home: build.home, names: places.names, now: now, calendar: calendar, config: config
        )
        var factsByID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        // Where each song is in the library, so a frozen era's additions are
        // found without going through the whole library for every era.
        let libraryIndex = Dictionary(grouping: library.indices, by: { library[$0].song.id })
        var playlists: [String: [Song]] = [:]
        /// The songs an era's playlist will have once saved. Built the first
        /// time it's asked for, since several clues below use the same one.
        func playlist(of draft: EraDraft) -> [Song] {
            if let built = playlists[draft.id] { return built }
            let songs = EraPlaylist.build(
                momentSongs: draft.momentIDs.reversed().map { matches[$0] ?? [] },
                added: Self.additions(to: draft.id, from: additions, frozen: saved[draft.id], library: library, index: libraryIndex),
                includeLoose: config.includeLoosePlaysInEraPlaylist,
                returned: returned[draft.id] ?? []
            ).map(\.song)
            playlists[draft.id] = songs
            return songs
        }
        let credits = Set(library.map(\.artist))
        var unnamedDays: [String: UnnamedEra.Day] = [:]
        var withUnknownPlaces = Set<String>()
        // Every day's photos together, so a few can be looked at at once.
        let dayPhotos = classifier == nil ? [:] : Dictionary(uniqueKeysWithValues: daysToTitle.map { day in
            (day.id, DayFacts.photosToClassify(of: day, byID: momentsByID, limit: config.dayPhotoSample))
        })
        let scenes = await classifier?.scenes(ofPhotos: daysToTitle.flatMap { dayPhotos[$0.id] ?? [] }) ?? [:]
        for draft in daysToTitle {
            let coordinate = DayFacts.coordinate(of: draft, byID: momentsByID)
            var day = DayFacts(date: draft.start, coordinate: coordinate, calendar: calendar, config: config)
            var unnamedDay = UnnamedEra.Day(place: coordinate)
            if let coordinate {
                let known = await placeNamerForDays.known(coordinate)
                day.place = known?.name?.locality
                if known == nil || known == .failed { withUnknownPlaces.insert(draft.id) }
            }
            if let trip = tripBefore[draft.id] {
                var stops = EraFacts.placeClusters(of: trip, byID: momentsByID, home: build.home).map { build.home.clusters[$0].centre }
                // None of the photos it has now is near a known stop.
                if stops.isEmpty { stops = [trip.centre].compactMap { $0 } }
                // Home tells whether the trip was abroad, however many stops it had.
                let home = build.home.home(on: trip.start)?.centre
                var names: [Coordinate: PlaceName] = [:]
                for place in stops + [home].compactMap({ $0 }) {
                    let known = await namer.known(place)
                    names[place] = known?.name
                    if known == nil || known == .failed { withUnknownPlaces.insert(draft.id) }
                }
                day.tripName = EraFacts.tripName(places: stops.compactMap { names[$0] }, home: home.flatMap { names[$0] })
                unnamedDay.tripPlaces = stops
                unnamedDay.tripHome = home
            }
            day.scene = PhotoScene.scene(of: (dayPhotos[draft.id] ?? []).map { scenes[$0] }, minShare: config.daySceneShare)
            let songs = playlist(of: draft)
            day.artist = DayFacts.artist(of: songs, credits: credits.union(songs.map(\.artist)), config: config)
            factsByID[draft.id]?.day = day
            unnamedDays[draft.id] = unnamedDay
        }

        let playCounts = Dictionary(library.map { ($0.song.id, $0.playCount) }, uniquingKeysWith: max)
        for draft in build.drafts where needsTitle(draft) {
            let songs = playlist(of: draft)
            factsByID[draft.id]?.spare = SpareClues(
                playlist: songs, credits: credits.union(songs.map(\.artist)), playCounts: playCounts, config: config
            )
        }

        var unnamedSeasons: [String: UnnamedEra.Season] = [:]
        if !seasonsToTitle.isEmpty {
            for draft in seasonsToTitle {
                let songs = playlist(of: draft)
                var season = SeasonFacts()
                season.artist = SeasonFacts.artist(of: songs, credits: credits.union(songs.map(\.artist)), config: config)
                // Every other era's, to tell what's usual. Only built when the
                // era has a genre that could stand out.
                season.genre = SeasonFacts.genre(
                    of: songs, others: build.drafts.filter { $0.id != draft.id }.map { playlist(of: $0) }, config: config
                )
                season.song = SeasonFacts.song(of: songs, playCounts: playCounts, config: config)
                func visitedPlace(minDays: Int) -> Coordinate? {
                    SeasonFacts.visitedPlace(
                        of: draft, byID: momentsByID, home: build.home, calendar: calendar, minDays: minDays, config: config
                    )
                }
                let often = visitedPlace(minDays: config.seasonVisitMinDays)
                let visited = often ?? visitedPlace(minDays: config.spareVisitMinDays)
                if let visited {
                    let known = await placeNamerForDays.known(visited)
                    if often != nil {
                        season.visited = known?.name?.locality
                    } else {
                        factsByID[draft.id]?.spare?.visited = known?.name?.locality
                    }
                    if known == nil || known == .failed { withUnknownPlaces.insert(draft.id) }
                }
                let spot = SeasonFacts.mainSpot(of: draft, byID: momentsByID, home: build.home, calendar: calendar, config: config)
                if let spot {
                    let known = await placeNamerForDays.known(spot)
                    season.spot = known?.name?.locality
                    if known == nil || known == .failed { withUnknownPlaces.insert(draft.id) }
                }
                factsByID[draft.id]?.season = season
                unnamedSeasons[draft.id] = UnnamedEra.Season(visited: visited, isSpare: often == nil, spot: spot)
            }
        }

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
        var unnamed: [UnnamedEra] = []
        var titles = EraTitles()
        for draft in build.drafts {
            let facts = factsByID[draft.id]!
            let saved = saved[draft.id]
            let canRename = saved.map { rewritesTitle(draft.id) || Self.canRename($0, facts: facts, narrator: narrator) } ?? true
            var hasUnknownPlaces = false
            if canRename {
                let clusters = EraFacts.placeClusters(of: draft, byID: momentsByID, home: build.home)
                let homeCluster = EraFacts.homeCluster(ofTrip: draft, to: clusters, home: build.home)
                hasUnknownPlaces = (clusters + [homeCluster].compactMap { $0 }).contains(where: places.unknown.contains)
                    || withUnknownPlaces.contains(draft.id)
                if hasUnknownPlaces {
                    unnamed.append(UnnamedEra(
                        id: draft.id, places: clusters.map { build.home.clusters[$0].centre },
                        home: homeCluster.map { build.home.clusters[$0].centre },
                        day: unnamedDays[draft.id], season: unnamedSeasons[draft.id]
                    ))
                }
            }
            // A frozen era keeps its title until there are places to put in
            // it, or, when all titles are written again, none left to find.
            // A one-day era's title says something either way. A season's waits
            // for every place, so it isn't renamed twice.
            let isWaiting = if let day = facts.day {
                !day.hasPlaceOrTrip && hasUnknownPlaces
            } else if facts.season != nil {
                hasUnknownPlaces
            } else {
                facts.placeNames.isEmpty && (hasUnknownPlaces || !rewritesTitle(draft.id))
            }
            if let saved, !canRename || isWaiting {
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

    /// The library additions an era will have once saved: a frozen one keeps
    /// those it has. `index` says where each song id is in `library`.
    private static func additions(
        to id: String, from additions: [String: [EraSong]], frozen: FrozenEra?,
        library: [LibrarySongSnapshot], index: [String: [Int]]
    ) -> [EraSong] {
        guard let frozen, !frozen.addedSongIDs.isEmpty else { return additions[id] ?? [] }
        // In library order, so copies of a song always sort the same way.
        return frozen.addedSongIDs.flatMap { index[$0] ?? [] }.sorted().map { library[$0] }
            .sorted { ($1.playCount, $0.song.id) < ($0.playCount, $1.song.id) }
            .map { EraSong(song: $0.song, evidence: .libraryAdded, score: Double($0.playCount)) }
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
        placeless.season?.visited = nil
        placeless.season?.spot = nil
        placeless.day?.place = nil
        placeless.day?.tripName = nil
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
