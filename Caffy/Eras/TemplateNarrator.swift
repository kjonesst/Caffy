import Foundation

/// The words on an era's card.
nonisolated struct EraContent: Hashable, Sendable {
    let title: String
    /// One line on the era's music.
    let summary: String
    /// The short handwritten label, such as "2026" or "Mar 2026".
    let whenLabel: String

    /// What the era's playlist is called: the title with the when-label, as in
    /// "Spring in Hobart · 2025". Apple Music shows no date beside a playlist,
    /// while the card shows both anyway. A title that already ends with a year
    /// from the label stays as it is.
    var playlistName: String {
        Self.playlistName(title: title, whenLabel: whenLabel)
    }

    /// `name` as it's compared with other names: two that differ only in case,
    /// accents, spacing or the dot before a date would look the same in a list.
    static func nameKey(_ name: String) -> String {
        name.replacing("·", with: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func playlistName(title: String, whenLabel: String) -> String {
        // "2026", "Feb 2026", or "2025–26", which is two years.
        var years = whenLabel.split { !$0.isNumber }.map(String.init)
        if years.count == 2, years[0].count == 4, years[1].count == 2 {
            years[1] = years[0].prefix(2) + years[1]
        }
        guard !whenLabel.isEmpty, !years.contains(where: { title.hasSuffix(" \($0)") }) else { return title }
        return "\(title) · \(whenLabel)"
    }
}

/// Writes an era's title, summary and when-label from its facts.
///
/// `TemplateNarrator` does this with fixed templates now. An on-device
/// language model can implement this later, with the templates as fallback.
nonisolated protocol EraNarrator: Sendable {
    func content(for facts: EraFacts) async -> EraContent
}

/// Writes era titles from templates: deterministic, testable and free.
///
/// Where several wordings fit, the era's id picks one with `StableHash`, so
/// the same era always reads the same.
///
/// The templates are English only for now. Month names are spelled out here
/// rather than taken from the device's locale, so titles never mix languages.
nonisolated struct TemplateNarrator: EraNarrator {
    let calendar: Calendar
    /// The current time, for the when-label of an era that's still going.
    let now: Date
    var config: EraBuildConfig = .standard

    func content(for facts: EraFacts) -> EraContent {
        EraContent(title: title(for: facts), summary: summary(for: facts), whenLabel: whenLabel(for: facts))
    }

    // MARK: - Titles

    /// The best title that fits the card.
    ///
    /// Every title follows one style: sentence case, "&" only between places,
    /// no colons, no comma before a year, and at most
    /// `EraBuildConfig.maxTitleLength` characters.
    ///
    /// Two eras can get the same title; `EraTitles` then gives the later one
    /// one of its `alternatives(for:)`.
    func title(for facts: EraFacts) -> String {
        let titles = switch facts.kind {
        case .trip: tripTitles(for: facts)
        case .outing: dayTitles(for: facts)
        case .home: homeTitles(for: facts)
        }
        // The last one has no names in it, so it always fits.
        return titles.first(where: fits) ?? titles[titles.count - 1]
    }

    /// Other titles for an era whose `title(for:)` is already another era's,
    /// best first. These can use clues that don't stand out enough for an
    /// ordinary title (`SpareClues`), but everything they say is true.
    func alternatives(for facts: EraFacts) -> [String] {
        let titles = switch facts.kind {
        case .trip: tripAlternatives(for: facts)
        case .outing, .home: homeAlternatives(for: facts)
        }
        var seen: Set = [title(for: facts)]
        return titles.filter { fits($0) && seen.insert($0).inserted }
    }

    private func fits(_ title: String) -> Bool { title.count <= config.maxTitleLength }

    /// Wordings for a trip, best first. A trip's places say it best; its music
    /// only comes in without them.
    private func tripTitles(for facts: EraFacts) -> [String] {
        let stay = duration(of: facts)
        var titles = placedTripTitles(for: facts)
        if let artist = dominantArtist(in: facts.listening) { titles.append(stay + Self.with + artist) }
        if isAllNewMusic(facts) { titles.append("\(stay) away" + Self.allNewMusic) }
        return titles + ["\(stay) away"]
    }

    /// The ones that say where it was. When some have to be left out, the
    /// newest photo's place never is: it's the last one.
    private func placedTripTitles(for facts: EraFacts) -> [String] {
        let places = facts.placeNames
        guard let newest = places.last else { return [] }
        let stay = duration(of: facts)
        let leavesPlacesOut = facts.preview?.leavesPlacesOut ?? false
        var titles: [String] = []

        if places.count > 1 || leavesPlacesOut, let country = facts.countryAbroad {
            titles.append("\(stay) in \(Self.inSentence(country: country))")
        }
        if !leavesPlacesOut {
            switch places.count {
            case 1: return titles + ["\(stay) in \(newest)", newest]
            case 2: titles.append("\(places[0]) & \(newest)")
            default:
                if isRoadTrip(facts) { titles.append("\(places[0]) to \(newest)") }
                if places.count == 3 { titles.append("\(places[0]), \(places[1]) & \(newest)") }
            }
        }
        if places.count > 2 || (leavesPlacesOut && places.count == 2) {
            titles.append("\(places[places.count - 2]), \(newest) and more")
        }
        return titles + ["\(newest) and more"]
    }

    /// Its places with its music, then its places, then its music.
    private func tripAlternatives(for facts: EraFacts) -> [String] {
        let places = facts.placeNames
        let artists = Self.unique([dominantArtist(in: facts.listening)].compactMap { $0 } + (facts.spare?.artists ?? []))
        let stay = duration(of: facts)
        let month = month(of: facts)
        let placed = placedTripTitles(for: facts)

        // One place alone only fits when all the photos are from there.
        let only = places.count == 1 ? places[0] : nil

        var titles: [String] = []
        if let only { titles += artists.map { only + Self.with + $0 } }
        if isAllNewMusic(facts), let best = placed.first(where: fits) { titles.append(best + Self.allNewMusic) }
        if places.count == 2 { titles.append("\(places[0]) & \(places[1]) in \(month)") }
        if let only { titles.append("\(only) in \(month)") }
        titles += placed
        titles += artists.map { stay + Self.with + $0 }
        return titles + ["\(stay) in \(month)"] + tripTitles(for: facts)
    }

    private func isAllNewMusic(_ facts: EraFacts) -> Bool {
        facts.newMusicShare.map { $0 >= config.newMusicShare } ?? false
    }

    /// Three or more stops in a few days, each a drive from the last.
    private func isRoadTrip(_ facts: EraFacts) -> Bool {
        guard facts.placeNames.count >= 3, let leg = facts.longestLeg else { return false }
        return leg <= config.roadTripMaxLeg && nights(of: facts) <= config.roadTripMaxNights
    }

    /// Wordings for a home era, best first.
    ///
    /// Where the photos on the card were taken comes first, when that's somewhere
    /// particular: a place the user kept going to, or a new spot most photos
    /// are from. The area around home isn't, so the era's music goes with it,
    /// and only while it's news (`EraFacts.newsworthyHome`). After that the
    /// era is about its music, or its season.
    private func homeTitles(for facts: EraFacts) -> [String] {
        if isOneDay(facts) { return dayTitles(for: facts) }
        if isFewDays(facts) {
            return [facts.titlePlace, month(of: facts)].compactMap { $0 }.map { "A few days in \($0)" }
        }
        let area = facts.newsworthyHome
        if let change = facts.homeChange {
            // A move is worth saying even when the photos don't show where to.
            switch change {
            case .newHome: return [area.map { "New in \($0)" }, "A new home"].compactMap { $0 }
            case .backHome: return [area.map { "Back in \($0)" }, "Back home"].compactMap { $0 }
            }
        }
        let clues = standoutClues(of: facts)
        var titles = visitTitles(for: facts)
        if let spot = facts.newsworthySpot { titles += plainTitles(for: facts, in: spot) }
        if let area { titles += musicTitles(for: facts, clues, in: area) + plainTitles(for: facts, in: area) }
        return titles + musicTitles(for: facts, clues) + [atHome(facts)]
    }

    /// Its place with its music, then other places, then its music. Home's
    /// name comes last when it isn't news: still better than a date.
    private func homeAlternatives(for facts: EraFacts) -> [String] {
        let clues = allClues(of: facts)
        let firstMonth = month(of: facts)

        if isOneDay(facts) {
            let weekday = facts.day?.weekday.map { Self.weekdayNames[$0 - 1] } ?? "A day"
            let artists = Self.unique([facts.day?.artist].compactMap { $0 } + (facts.spare?.artists ?? []))
            var titles: [String] = []
            if let place = facts.day?.place { titles += artists.map { place + Self.with + $0 } }
            titles += placedDayTitles(for: facts)
            if let place = facts.day?.place { titles.append("\(place) in \(firstMonth)") }
            return titles + dayTitles(for: facts) + artists.map { weekday + Self.with + $0 }
        }
        if isFewDays(facts) {
            var titles: [String] = []
            if let place = facts.titlePlace {
                titles += clues.artists.map { place + Self.with + $0 } + ["\(place) in \(firstMonth)"]
            }
            return titles + ["A few days in \(firstMonth)"] + clues.artists.map { "A few days" + Self.with + $0 }
        }

        let area = facts.newsworthyHome
        let (season, across) = seasonNames(of: facts)
        let seasons = [across, season].compactMap { $0 }
        let lastMonth = Self.monthNames[calendar.component(.month, from: facts.lastPhoto) - 1]
        let months = firstMonth == lastMonth ? firstMonth : "\(firstMonth) to \(lastMonth)"

        var titles: [String] = []
        if facts.homeChange != nil {
            let home = title(for: facts)
            titles += clues.artists.map { home + Self.with + $0 }
        } else if let visited = facts.season?.visited {
            titles += clues.artists.map { "\(visited) days" + Self.with + $0 }
        }
        if let place = facts.titlePlace { titles += musicTitles(for: facts, clues, in: place) }

        titles += visitTitles(for: facts)
        if let spot = facts.newsworthySpot { titles += plainTitles(for: facts, in: spot) }
        if let visited = facts.spare?.visited, visited != facts.areaName, visited != facts.season?.spot {
            titles += seasons.map { "\($0) and a day in \(visited)" }
        }
        if let area { titles += plainTitles(for: facts, in: area) }
        if let place = facts.titlePlace { titles.append("\(months) in \(place)") }

        titles += musicTitles(for: facts, clues)
        // Two months fill a Library print without the place. By themselves
        // they could be any year's, so they come with it.
        titles += [atHome(facts), firstMonth == lastMonth ? "\(firstMonth) at home" : addingYear(to: months, for: facts)]
        if area == nil, let home = facts.placeNames.first {
            titles += musicTitles(for: facts, clues, in: home) + plainTitles(for: facts, in: home)
        }
        return titles
    }

    /// `title` with its year when it's nothing but two months: "September to
    /// November 2021", or "Dec 2021 to Feb 2022", shortened so that a Library
    /// print doesn't cut the year off. Any other title stays as it is. Also
    /// for titles saved before these had a year.
    func addingYear(to title: String, for facts: EraFacts) -> String {
        let months = title.components(separatedBy: " to ")
        guard months.count == 2, months.allSatisfy(Self.monthNames.contains) else { return title }
        let first = calendar.component(.year, from: facts.start)
        let last = calendar.component(.year, from: facts.lastPhoto)
        guard last > first else { return "\(title) \(first)" }
        // "Sep" for "September", like `shortMonthNames`.
        return "\(months[0].prefix(3)) \(first) to \(months[1].prefix(3)) \(last)"
    }

    /// An outing, or a finished home era with photos from just one day.
    private func isOneDay(_ facts: EraFacts) -> Bool {
        facts.kind == .outing || !facts.isCurrent && calendar.isDate(facts.start, inSameDayAs: facts.lastPhoto)
    }

    /// A finished home era with too little in it to call it a season.
    private func isFewDays(_ facts: EraFacts) -> Bool {
        !facts.isCurrent && facts.momentCount <= config.fewMoments
            && calendar.isDate(facts.start, equalTo: facts.lastPhoto, toGranularity: .month)
    }

    /// The season an era was mostly in, and how to say it was in two.
    private func seasonNames(of facts: EraFacts) -> (season: String, across: String?) {
        (season(of: Self.middle(of: facts), latitude: facts.latitude),
         seasonsAcross(facts).map { "\($0.first) into \($0.last.lowercased())" })
    }

    /// A season's titles that say only when it was, and where.
    private func plainTitles(for facts: EraFacts, in place: String) -> [String] {
        let (season, across) = seasonNames(of: facts)
        return [across, season].compactMap { $0 }.map { "\($0) in \(place)" }
    }

    /// The season's title that needs no names: "Spring into summer", or "Spring at home".
    private func atHome(_ facts: EraFacts) -> String {
        let (season, across) = seasonNames(of: facts)
        return across ?? "\(season) at home"
    }

    /// A season's titles that say where the user kept going.
    private func visitTitles(for facts: EraFacts) -> [String] {
        guard let visited = facts.season?.visited, visited != facts.areaName, visited != facts.season?.spot else { return [] }
        let (season, across) = seasonNames(of: facts)
        return [across, season].compactMap { $0 }.map { $0 + Self.days(in: visited) }
    }

    /// What a season's title can say about its music, each best first.
    private struct MusicClues {
        /// Has a big share of the plays Caffy saw happen (see `dominantArtist`).
        var onRepeat: String?
        var artists: [String]
        var genrePhrases: [String]
        var songs: [String]
    }

    /// Only the music that clearly stands out.
    private func standoutClues(of facts: EraFacts) -> MusicClues {
        let onRepeat = dominantArtist(in: facts.listening)
        return MusicClues(
            onRepeat: onRepeat,
            artists: Self.unique([onRepeat, facts.season?.artist].compactMap { $0 }),
            genrePhrases: [facts.season?.genrePhrase].compactMap { $0 },
            songs: [facts.season?.song].compactMap { $0 }
        )
    }

    /// The same, followed by the music that doesn't (`SpareClues`).
    private func allClues(of facts: EraFacts) -> MusicClues {
        var clues = standoutClues(of: facts)
        guard let spare = facts.spare else { return clues }
        clues.artists = Self.unique(clues.artists + spare.artists)
        clues.genrePhrases = Self.unique(clues.genrePhrases + [spare.genrePhrase].compactMap { $0 })
        clues.songs = Self.unique(clues.songs + spare.songs)
        return clues
    }

    /// A season's titles that say what it sounded like, best first: with
    /// `place`, or by themselves without one.
    private func musicTitles(for facts: EraFacts, _ clues: MusicClues, in place: String? = nil) -> [String] {
        let (season, across) = seasonNames(of: facts)
        /// How to say when it was, best first.
        let seasons = [across, season].compactMap { $0 }
        let ending = place.map { " in \($0)" } ?? ""

        var titles: [String] = []
        if let place {
            titles += clues.artists.map { place + Self.with + $0 }
        } else {
            if let artist = clues.onRepeat { titles.append(artist + Self.onRepeat) }
            titles += clues.artists.flatMap { artist in seasons.map { $0 + Self.with + artist } }
        }
        if let pace = facts.listeningPace, pace <= config.quietPace || pace >= config.loudPace {
            titles.append("A \(pace <= config.quietPace ? "quiet" : "loud") \(season.lowercased())" + ending)
        }
        if across == nil {
            titles += clues.genrePhrases.map { "\($0) \(season.lowercased())" + ending }
        }
        titles += clues.songs.flatMap { song in seasons.map { $0 + Self.of(song: song) + ending } }
        return titles
    }

    /// Wordings for an outing or a home era of just one day, best first: with its place,
    /// then without, in case it's unknown or its name is too long.
    private func dayTitles(for facts: EraFacts) -> [String] {
        let day = dayFacts(of: facts)
        let weekday = day.weekday.map { Self.weekdayNames[$0 - 1] }
        let month = month(of: facts)

        var titles = placedDayTitles(for: facts)
        if let occasion = day.occasion { titles.append(occasion) }
        if let scene = day.scene { titles.append("\(scene.phrase) in \(month)") }
        if let artist = day.artist { titles.append((weekday ?? "A day") + Self.with + artist) }
        titles.append("\(Self.aDay(weekday)) in \(month)")
        return titles
    }

    /// The ones that say where the day was. A day's
    /// place is a suburb, so it doesn't need its music.
    private func placedDayTitles(for facts: EraFacts) -> [String] {
        let day = dayFacts(of: facts)
        var titles: [String] = []
        if let place = day.place {
            if let occasion = day.occasion { titles.append("\(occasion) in \(place)") }
            if let scene = day.scene { titles.append("\(scene.phrase) in \(place)") }
            titles.append("\(Self.aDay(day.weekday.map { Self.weekdayNames[$0 - 1] })) in \(place)")
            if let artist = day.artist { titles.append(place + Self.with + artist) }
        }
        return titles
    }

    private func dayFacts(of facts: EraFacts) -> DayFacts {
        facts.day ?? DayFacts(date: facts.start, coordinate: nil, calendar: calendar, config: config)
    }

    /// "A Friday", or "A day" when the weekday isn't known.
    private static func aDay(_ weekday: String?) -> String { weekday.map { "A \($0)" } ?? "A day" }

    private static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    private func month(of facts: EraFacts) -> String {
        Self.monthNames[calendar.component(.month, from: facts.start) - 1]
    }

    /// The seasons a long era starts and ends in, when they differ.
    private func seasonsAcross(_ facts: EraFacts) -> (first: String, last: String)? {
        guard facts.lastPhoto.timeIntervalSince(facts.start) >= config.longEraLength else { return nil }
        let first = season(of: facts.start.addingTimeInterval(config.longEraEdge), latitude: facts.latitude)
        let last = season(of: facts.lastPhoto.addingTimeInterval(-config.longEraEdge), latitude: facts.latitude)
        return first == last ? nil : (first, last)
    }

    /// Halfway between an era's first and last photos.
    static func middle(of facts: EraFacts) -> Date {
        facts.start.addingTimeInterval(facts.lastPhoto.timeIntervalSince(facts.start) / 2)
    }

    static let onRepeat = " on repeat"
    static let with = " with "
    static func days(in place: String) -> String { " and \(place) days" }
    static func of(song: String) -> String { " of “\(song)”" }
    static let allNewMusic = ", all new music"

    /// Countries that take "the" in a sentence, as in "Ten days in the Maldives".
    private static let countriesWithThe: Set<String> = [
        "Bahamas", "Central African Republic", "Cook Islands", "Czech Republic", "Dominican Republic", "Falkland Islands",
        "Faroe Islands", "Gambia", "Maldives", "Marshall Islands", "Netherlands", "Philippines", "Seychelles",
        "Solomon Islands", "United Arab Emirates", "United Kingdom", "United States"
    ]

    static func inSentence(country: String) -> String {
        countriesWithThe.contains(country) ? "the \(country)" : country
    }

    /// The artist with at least `dominantArtistShare` of a stretch's plays,
    /// when there's enough listening to say.
    private func dominantArtist(in listening: ListeningProfile) -> String? {
        guard listening.playCount >= config.musicMinPlays, let top = listening.topArtists(1).first else { return nil }
        return Double(top.plays) / Double(listening.playCount) >= config.dominantArtistShare ? top.artist : nil
    }

    // MARK: - Trip length

    /// How many nights a trip lasted: the number of times it passed the
    /// overnight cutoff hour (04:00).
    func nights(of facts: EraFacts) -> Int {
        let shift = TimeInterval(config.overnightCutoffHour * 60 * 60)
        let first = calendar.startOfDay(for: facts.start.addingTimeInterval(-shift))
        let last = calendar.startOfDay(for: facts.lastPhoto.addingTimeInterval(-shift))
        return max(0, calendar.dateComponents([.day], from: first, to: last).day ?? 0)
    }

    /// "A night", "A weekend", "Three days", "A week", "Three weeks"…
    private func duration(of facts: EraFacts) -> String {
        let nights = nights(of: facts)
        let days = nights + 1
        switch nights {
        case ...0: return "A day"
        case 1: return "A night"
        case 2...3 where includesSaturdayNight(facts, nights: nights): return "A weekend"
        case 2...6, 9...12: return "\(Self.spelled(days).capitalizedFirst) days"
        case 7...8: return "A week"
        case 13...17: return "Two weeks"
        case 18...24: return "Three weeks"
        default: return "\(Self.spelled(Int((Double(days) / 7).rounded())).capitalizedFirst) weeks"
        }
    }

    private func includesSaturdayNight(_ facts: EraFacts, nights: Int) -> Bool {
        let shift = TimeInterval(config.overnightCutoffHour * 60 * 60)
        let firstEvening = calendar.startOfDay(for: facts.start.addingTimeInterval(-shift))
        return (0..<nights).contains { night in
            let evening = calendar.date(byAdding: .day, value: night, to: firstEvening)!
            // In the Gregorian calendar, weekday 7 is Saturday.
            return calendar.component(.weekday, from: evening) == 7
        }
    }

    // MARK: - Seasons

    /// The season `date` falls in, by meteorological season (three whole
    /// months each), flipped south of the equator. Northern when unknown.
    private func season(of date: Date, latitude: Double?) -> String {
        let month = calendar.component(.month, from: date)
        let northern = ["Winter", "Spring", "Summer", "Autumn"]
        // December, January and February are season 0.
        let index = (month % 12) / 3
        let isSouthern = (latitude ?? 0) < 0
        return northern[isSouthern ? (index + 2) % 4 : index]
    }

    // MARK: - Summaries

    func summary(for facts: EraFacts) -> String {
        let listening = facts.listening
        guard listening.playCount >= config.musicMinPlays else {
            return facts.kind == .home ? "A quiet one for music." : "No music on this one."
        }
        let artists = listening.topArtists(2).map(\.artist)

        if facts.kind != .home {
            return artists.count == 1
                ? "The soundtrack: \(artists[0])."
                : "The soundtrack: \(artists[0]) and \(artists[1])."
        }
        if let shift = genreShift(from: facts.previousListening, to: listening) {
            return shift
        }
        if let top = listening.topArtists(1).first, Double(top.plays) / Double(listening.playCount) >= 0.5 {
            return "Hardly anything but \(top.artist)."
        }
        // The top artist has under half the plays, so there's a second one.
        return "Mostly \(artists[0]) and \(artists[1])."
    }

    /// One line on how the genres changed since the previous era, such as
    /// "Chillout takes over, and Drum & bass arrives.", or `nil` when they
    /// didn't change much or there's too little to compare.
    private func genreShift(from previous: ListeningProfile?, to current: ListeningProfile) -> String? {
        guard let previous, previous.playCount >= config.musicMinPlays else { return nil }
        let before = Self.genreShares(previous)
        let now = Self.genreShares(current)
        guard let topBefore = before.first?.genre, let topNow = now.first?.genre else { return nil }

        let shareBefore = Dictionary(uniqueKeysWithValues: before.map { ($0.genre, $0.share) })
        let arrival = now.first { $0.genre != topNow && $0.share >= 0.2 && (shareBefore[$0.genre] ?? 0) < 0.05 }?.genre

        switch (topNow != topBefore, arrival) {
        case (true, let arrival?): return "\(topNow.capitalizedFirst) takes over, and \(arrival) arrives."
        case (true, nil): return "\(topNow.capitalizedFirst) takes over from \(topBefore)."
        case (false, let arrival?): return "\(arrival.capitalizedFirst) arrives alongside \(topNow)."
        case (false, nil): return nil
        }
    }

    /// Each genre's share of the plays that have one, biggest first, then by name.
    private static func genreShares(_ listening: ListeningProfile) -> [(genre: String, share: Double)] {
        let total = listening.genrePlays.values.reduce(0, +)
        guard total > 0 else { return [] }
        return listening.genrePlays
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { (genre: $0.key, share: Double($0.value) / Double(total)) }
    }

    // MARK: - When-labels

    /// "2026" for an era within one year, "2025–26" across years, and
    /// "Mar 2026" for a trip or an outing.
    func whenLabel(for facts: EraFacts) -> String {
        let startYear = calendar.component(.year, from: facts.start)
        if facts.kind != .home {
            return "\(Self.shortMonthNames[calendar.component(.month, from: facts.start) - 1]) \(startYear)"
        }
        let endYear = calendar.component(.year, from: facts.end ?? max(now, facts.lastPhoto))
        guard endYear > startYear else { return "\(startYear)" }
        return "\(startYear)–\(String(format: "%02d", endYear % 100))"
    }

    // MARK: - Words

    static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ]

    /// Sunday first, like `Calendar`'s weekdays.
    static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    static let shortMonthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static let numberWords = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty"
    ]

    /// "three" for 3. Numbers above twenty stay as digits.
    static func spelled(_ number: Int) -> String {
        numberWords.indices.contains(number) ? numberWords[number] : "\(number)"
    }
}

private extension String {
    /// The string with its first letter in upper case, the rest untouched.
    nonisolated var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}
