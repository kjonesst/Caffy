import Foundation

/// Everything a title and summary are written from, for one era.
///
/// Plain facts with no wording in them, so the same facts can go to the
/// template narrator now and an on-device language model later.
nonisolated struct EraFacts: Equatable, Sendable {
    /// How an era relates to where the user lived before it.
    enum HomeChange: Equatable, Sendable {
        /// Living somewhere the user hasn't lived before.
        case newHome
        /// Back in a place the user lived before.
        case backHome
    }

    let id: String
    let kind: EraKind
    let start: Date
    /// `nil` for the era the user is living through now.
    let end: Date?
    /// When the era's last photo was taken.
    let lastPhoto: Date
    let momentCount: Int
    /// Set when the era starts because the user moved.
    let homeChange: HomeChange?
    /// Whether an earlier era already said where home is. Its name is news
    /// once; after that, every season would only repeat it.
    var isUsualHome = false
    /// The places the title can name, each once: the ones its card's photos
    /// show (see `EraPreview`). For a home era, the one suburb at home they're
    /// all from, if they are. For a trip, where they're from in the order the
    /// user was last there, so the newest photo's place is last. Empty when
    /// no name is known, or not yet (see `UnnamedEra`).
    var placeNames: [String]
    /// The latitude of the era's place, to tell southern seasons from
    /// northern ones. `nil` when no photo has a location.
    let latitude: Double?
    /// Everything played during the era. A home era leaves out the days of
    /// trips and the hours of outings inside it; a trip covers its whole days,
    /// travel included.
    let listening: ListeningProfile
    /// The previous home era's listening, for describing how music changed.
    /// `nil` for trips and for the first home era.
    let previousListening: ListeningProfile?
    /// Where its card's photos were taken, which decides `placeNames` and the
    /// places in `day`, `season` and `spare`.
    var preview: EraPreview? = nil
    /// What the area around home is called, whether or not the photos show
    /// it. Never in a title: only for telling whether a place is home again.
    var areaName: String? = nil
    /// The country all of a trip's places are in, when home is in another one.
    var countryAbroad: String? = nil
    /// The longest distance, in metres, between one stop of a trip and the
    /// next. `nil` with fewer than two stops.
    var longestLeg: Double? = nil
    /// A home era's plays per day, as a multiple of the user's usual at home
    /// outside it. Counts only plays Caffy saw happen: before recording began
    /// there's one play per song at most, which would make every older era
    /// look quiet. `nil` without enough recorded time to compare.
    var listeningPace: Double? = nil
    /// The share of a trip's plays that were of songs added to the library
    /// just before it or during it. Also counts only plays Caffy saw happen.
    /// `nil` with too few.
    var newMusicShare: Double? = nil
    /// Set for an outing, and a finished home era whose photos are all from one day.
    var day: DayFacts? = nil
    /// Set for other home eras whose title is being written.
    var season: SeasonFacts? = nil
    /// Set for every era whose title is being written, in case that title is
    /// already another era's.
    var spare: SpareClues? = nil

    var isCurrent: Bool { end == nil }

    /// The area around home, when it's worth saying: it's the first era there,
    /// or the user just moved.
    var newsworthyHome: String? { isUsualHome && homeChange == nil ? nil : placeNames.first }

    /// The one spot most of its photos are from, unless that only says the
    /// name of home again.
    var newsworthySpot: String? { newsworthyHome == nil && season?.spot == areaName ? nil : season?.spot }

    /// The most precise name for where a home era was that's worth saying:
    /// the spot most of its photos are from, or else the area around home.
    var titlePlace: String? { newsworthySpot ?? newsworthyHome }
}

nonisolated extension EraFacts {
    /// Gathers the facts for every draft, in the same order.
    ///
    /// `names` maps place cluster ids (see `HomeTimeline.clusters`) to their
    /// names, as found by `knownPlaces(for:moments:home:namer:)`. The facts
    /// have no places a title can name until `setShownPlaces(_:)`.
    static func make(
        for drafts: [EraDraft],
        moments: [PhotoMoment],
        plays: [ListeningEvent],
        library: [LibrarySongSnapshot] = [],
        home: HomeTimeline,
        names: [Int: PlaceName],
        now: Date,
        calendar: Calendar,
        config: EraBuildConfig = .standard
    ) -> [EraFacts] {
        let byID = Dictionary(moments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sortedPlays = plays.sorted { ($0.interval.start, $0.song.id) < ($1.interval.start, $1.song.id) }
        let ordered = drafts.sorted { ($0.start, $0.id) < ($1.start, $1.id) }

        // Trips own the whole local days they cover, so the travel there and
        // back counts as the trip's music and not the season's.
        let tripDays = ordered
            .filter { $0.kind == .trip }
            .map { wholeDays(from: $0.start, to: lastPhoto(of: $0, byID: byID), calendar: calendar) }

        // An outing only owns its own hours: the rest of its day was at home.
        let outingTimes = ordered
            .filter { $0.kind == .outing }
            .map { outingTime(from: $0.start, to: lastPhoto(of: $0, byID: byID), config: config) }

        let pace = ListeningPace(plays: sortedPlays, tripDays: tripDays, now: now, calendar: calendar, config: config)

        var facts: [String: EraFacts] = [:]
        var previousHome: (listening: ListeningProfile, clusterID: Int?)?
        var homesLivedIn = Set<Int>()
        /// Homes an era's title has had the chance to name.
        var homesNamed = Set<Int>()

        for draft in ordered {
            let last = lastPhoto(of: draft, byID: byID)

            switch draft.kind {
            case .trip:
                let days = wholeDays(from: draft.start, to: last, calendar: calendar)
                let destinations = placeClusters(of: draft, byID: byID, home: home)
                let tripPlays = Self.plays(in: days, from: sortedPlays, excluding: [])
                var trip = EraFacts(
                    id: draft.id,
                    kind: .trip,
                    start: draft.start,
                    end: draft.end,
                    lastPhoto: last,
                    momentCount: draft.momentIDs.count,
                    homeChange: nil,
                    placeNames: [],
                    latitude: draft.centre?.latitude,
                    listening: ListeningProfile(tripPlays),
                    previousListening: nil
                )
                let homeName = homeCluster(ofTrip: draft, to: destinations, home: home).flatMap { names[$0] }
                trip.setStops(destinations.compactMap { names[$0] }, home: homeName)
                let preview = EraPreview(of: draft, byID: byID, home: home, config: config)
                trip.preview = preview
                trip.preview?.leavesPlacesOut = destinations.contains { id in
                    !preview.spots.contains { home.cluster(containing: $0)?.id == id }
                }
                trip.longestLeg = zip(destinations, destinations.dropFirst())
                    .map { home.clusters[$0].centre.distance(to: home.clusters[$1].centre) }
                    .max()
                trip.newMusicShare = newMusicShare(of: tripPlays, from: draft.start, to: days.end, library: library, calendar: calendar, config: config)
                facts[draft.id] = trip

            case .outing:
                let time = outingTime(from: draft.start, to: last, config: config)
                var outing = EraFacts(
                    id: draft.id,
                    kind: .outing,
                    start: draft.start,
                    end: draft.end,
                    lastPhoto: last,
                    momentCount: draft.momentIDs.count,
                    homeChange: nil,
                    // Its suburb is in `day`.
                    placeNames: [],
                    latitude: draft.centre?.latitude,
                    listening: ListeningProfile(Self.plays(in: time, from: sortedPlays, excluding: [])),
                    previousListening: nil
                )
                outing.preview = EraPreview(of: draft, byID: byID, home: home, config: config)
                facts[draft.id] = outing

            case .home:
                let interval = DateInterval(start: draft.start, end: max(draft.start, draft.end ?? now))
                let listening = ListeningProfile(Self.plays(in: interval, from: sortedPlays, excluding: tripDays + outingTimes))
                let clusterID = placeClusters(of: draft, byID: byID, home: home).first

                var change: HomeChange?
                if draft.startReason == .homeChange, let clusterID {
                    change = homesLivedIn.contains(clusterID) ? .backHome : .newHome
                }
                // A one-day era is titled by its suburb, not by home.
                let isOneDay = DayFacts.isOneDay(draft, byID: byID, calendar: calendar)
                let isUsualHome = clusterID.map(homesNamed.contains) ?? false
                if let clusterID, !isOneDay { homesNamed.insert(clusterID) }
                var season = EraFacts(
                    id: draft.id,
                    kind: .home,
                    start: draft.start,
                    end: draft.end,
                    lastPhoto: last,
                    momentCount: draft.momentIDs.count,
                    homeChange: change,
                    isUsualHome: isUsualHome,
                    placeNames: [],
                    latitude: draft.centre?.latitude,
                    listening: listening,
                    previousListening: previousHome?.listening,
                    listeningPace: pace?.pace(in: interval)
                )
                season.setStops(clusterID.flatMap { names[$0] }.map { [$0] } ?? [], home: nil)
                season.preview = EraPreview(of: draft, byID: byID, home: home, config: config)
                facts[draft.id] = season
                previousHome = (listening, clusterID)
                if let clusterID { homesLivedIn.insert(clusterID) }
            }
        }
        return drafts.map { facts[$0.id]! }
    }

    /// Sets what follows from the names of everywhere the era was, whether or
    /// not its card's photos show it: home, or a trip's stops. `home` is where
    /// the user lived at the time, for a trip.
    mutating func setStops(_ stops: [PlaceName], home: PlaceName?) {
        if kind == .trip {
            countryAbroad = Self.countryAbroad(of: stops, home: home)
        } else {
            areaName = stops.first?.locality
        }
    }

    /// Sets the places the title can name, from what looking up the
    /// `preview`'s spots gave. There are none until every spot has been looked
    /// up: one that's missing could be somewhere the title doesn't say.
    mutating func setShownPlaces(_ results: [Coordinate: PlaceLookupResult]) {
        guard let preview else { return }
        let isComplete = !preview.spots.contains { results.isMissing($0) }
        // Newest photo first. Two spots can share a town's name.
        var seen = Set<String>()
        let names = isComplete ? preview.spots.compactMap { results[$0]?.name?.locality }.filter { seen.insert($0).inserted } : []
        let only = names.count == 1 ? names[0] : nil

        switch kind {
        case .trip: placeNames = names.reversed()
        case .outing: placeNames = []
        case .home: placeNames = preview.isAtHome ? [only].compactMap { $0 } : []
        }
        // A day out can be in two suburbs, in the order they were visited.
        day?.place = (1...2).contains(names.count) ? names.reversed().joined(separator: " & ") : nil
        season?.spot = preview.showsMainSpot ? only : nil
        let newest = isComplete ? preview.spots.first.flatMap { results[$0]?.name?.locality } : nil
        season?.visited = preview.visit == .often ? newest : nil
        spare?.visited = preview.visit == .once ? newest : nil
    }

    /// The country all of `places` are in, when `home` is in another one.
    private static func countryAbroad(of places: [PlaceName], home: PlaceName?) -> String? {
        let countries = Set(places.map(\.country))
        guard countries.count == 1, let country = countries.first ?? nil, let homeCountry = home?.country, homeCountry != country else { return nil }
        return country
    }

    /// The place clusters whose names the eras need, lowest id first: each
    /// home era's home, each trip's destinations, and where a trip with
    /// several of them started from. Titles don't name these, only what the
    /// photos on the card show (`EraPreview`).
    static func clustersToName(for drafts: [EraDraft], moments: [PhotoMoment], home: HomeTimeline) -> [Int] {
        let byID = Dictionary(moments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(drafts.flatMap { draft in
            let clusters = placeClusters(of: draft, byID: byID, home: home)
            return clusters + [homeCluster(ofTrip: draft, to: clusters, home: home)].compactMap { $0 }
        }).sorted()
    }

    /// Where the user lived during a trip with several `destinations`. Its
    /// title names the country instead of them when that's not home's.
    /// `nil` for other eras, whose titles don't need it.
    static func homeCluster(ofTrip draft: EraDraft, to destinations: [Int], home: HomeTimeline) -> Int? {
        guard draft.kind == .trip, destinations.count > 1 else { return nil }
        return home.home(on: draft.start)?.id
    }

    /// The place clusters one era was in: a home era's home, or a trip's
    /// destinations as they were visited.
    static func placeClusters(of draft: EraDraft, byID: [String: PhotoMoment], home: HomeTimeline) -> [Int] {
        switch draft.kind {
        case .home:
            let id = draft.centre.flatMap(home.cluster(containing:))?.id ?? home.home(on: draft.start)?.id
            return id.map { [$0] } ?? []
        case .outing:
            // Its suburb says enough (see `DayFacts.place`).
            return []
        case .trip:
            return uniqueInOrder(draft.momentIDs.compactMap { byID[$0]?.coordinate.flatMap(home.cluster(containing:))?.id })
        }
    }

    /// What's known about the places the eras need, by cluster id.
    struct KnownPlaces {
        var names: [Int: PlaceName] = [:]
        /// Places that haven't been looked up yet, or whose lookup failed.
        /// A place that was looked up and has no name isn't one of these.
        var unknown: Set<Int> = []
    }

    /// Asks `namer` what it already knows about every place the eras need.
    /// Nothing is looked up, so this never waits for the network.
    static func knownPlaces(
        for drafts: [EraDraft],
        moments: [PhotoMoment],
        home: HomeTimeline,
        namer: some PlaceNamer
    ) async -> KnownPlaces {
        var places = KnownPlaces()
        for id in clustersToName(for: drafts, moments: moments, home: home) {
            switch await namer.known(home.clusters[id].centre) {
            case .found(let name): places.names[id] = name
            case .notFound: break
            case .failed, nil: places.unknown.insert(id)
            }
        }
        return places
    }

    // MARK: - Helpers

    private static func lastPhoto(of draft: EraDraft, byID: [String: PhotoMoment]) -> Date {
        draft.momentIDs.last.flatMap { byID[$0]?.end } ?? draft.end ?? draft.start
    }

    /// When an outing's music was playing: as long around its photos as songs
    /// match them in full.
    private static func outingTime(from start: Date, to end: Date, config: EraBuildConfig) -> DateInterval {
        DateInterval(
            start: start.addingTimeInterval(-config.matchWindowBefore), end: max(start, end).addingTimeInterval(config.matchWindowAfter)
        )
    }

    /// From midnight on `start`'s day to midnight after `end`'s day.
    private static func wholeDays(from start: Date, to end: Date, calendar: Calendar) -> DateInterval {
        let first = calendar.startOfDay(for: start)
        let last = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(start, end)))!
        return DateInterval(start: first, end: last)
    }

    /// Plays starting in `interval` (half-open) and in none of `excluded`.
    /// `plays` must be sorted by start.
    private static func plays(in interval: DateInterval, from plays: [ListeningEvent], excluding excluded: [DateInterval]) -> [ListeningEvent] {
        var low = 0
        var high = plays.count
        while low < high {
            let middle = (low + high) / 2
            if plays[middle].interval.start < interval.start { low = middle + 1 } else { high = middle }
        }
        let relevant = excluded.filter { $0.intersects(interval) }
        var result: [ListeningEvent] = []
        var index = low
        while index < plays.count, plays[index].interval.start < interval.end {
            let time = plays[index].interval.start
            if !relevant.contains(where: { $0.start <= time && time < $0.end }) {
                result.append(plays[index])
            }
            index += 1
        }
        return result
    }

    /// See `EraFacts.newMusicShare`. `plays` are the trip's.
    private static func newMusicShare(
        of plays: [ListeningEvent],
        from start: Date,
        to end: Date,
        library: [LibrarySongSnapshot],
        calendar: Calendar,
        config: EraBuildConfig
    ) -> Double? {
        let observed = plays.filter { !$0.isSeeded }
        guard observed.count >= config.musicMinPlays else { return nil }
        let from = start.addingTimeInterval(-config.additionLeadIn)
        var addedByDay: [Date: [String]] = [:]
        for song in library {
            guard let added = song.dateAdded, from <= added, added < end else { continue }
            addedByDay[calendar.startOfDay(for: added), default: []].append(song.song.id)
        }
        // A bulk day was an import or a library resync, not new music.
        let new = Set(addedByDay.values.filter { $0.count <= config.bulkDayThreshold }.joined())
        return Double(observed.count { new.contains($0.song.id) }) / Double(observed.count)
    }

    private static func uniqueInOrder(_ ids: [Int]) -> [Int] {
        var seen = Set<Int>()
        return ids.filter { seen.insert($0).inserted }
    }
}

nonisolated extension [Coordinate: PlaceLookupResult] {
    /// Whether `place` still has to be looked up (again).
    func isMissing(_ place: Coordinate) -> Bool { self[place] == nil || self[place] == .failed }
}
