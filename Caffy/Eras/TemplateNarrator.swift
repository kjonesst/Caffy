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
        case .home: homeAlternatives(for: facts)
        }
        var seen: Set = [title(for: facts)]
        return titles.filter { fits($0) && seen.insert($0).inserted }
    }

    private func fits(_ title: String) -> Bool { title.count <= config.maxTitleLength }

    /// Wordings for a trip, best first.
    private func tripTitles(for facts: EraFacts) -> [String] {
        let places = facts.placeNames
        let stay = duration(of: facts)
        var titles: [String] = []

        if places.count > 1, let country = facts.countryAbroad {
            titles.append("\(stay) in \(Self.inSentence(country: country))")
        }
        switch places.count {
        case 0: break
        case 1: titles += ["\(stay) in \(places[0])", places[0]]
        case 2: titles += ["\(places[0]) & \(places[1])", "\(places[0]) and more"]
        default:
            if isRoadTrip(facts) {
                titles.append("\(places[0]) to \(places[places.count - 1])")
            }
            if places.count == 3 {
                titles.append("\(places[0]), \(places[1]) & \(places[2])")
            }
            titles += ["\(places[0]), \(places[1]) and more", "\(places[0]) and more"]
        }
        titles.append("\(stay) away")

        if let share = facts.newMusicShare, share >= config.newMusicShare, let best = titles.first(where: fits) {
            titles.insert(best + Self.allNewMusic, at: 0)
        }
        return titles
    }

    private func tripAlternatives(for facts: EraFacts) -> [String] {
        let places = facts.placeNames
        let artists = facts.spare?.artists ?? []
        let stay = duration(of: facts)
        let month = month(of: facts)
        let away = "\(stay) away"

        var titles: [String] = []
        if let place = places.first { titles += artists.map { place + Self.with + $0 } }
        titles += artists.map { stay + Self.with + $0 }
        if places.count == 2 { titles.append("\(places[0]) & \(places[1]) in \(month)") }
        if let place = places.first { titles.append("\(place) in \(month)") }
        titles += tripTitles(for: facts).filter { !$0.hasPrefix(away) }
        return titles + ["\(stay) in \(month)", away]
    }

    /// Three or more stops in a few days, each a drive from the last.
    private func isRoadTrip(_ facts: EraFacts) -> Bool {
        guard facts.placeNames.count >= 3, let leg = facts.longestLeg else { return false }
        return leg <= config.roadTripMaxLeg && nights(of: facts) <= config.roadTripMaxNights
    }

    /// Wordings for a home era, best first.
    private func homeTitles(for facts: EraFacts) -> [String] {
        let place = facts.placeNames.first

        if isOneDay(facts) { return dayTitles(for: facts) }
        if isFewDays(facts) { return ["A few days in \(month(of: facts))"] }
        if let place, let change = facts.homeChange {
            switch change {
            case .newHome: return ["New in \(place)", "A new home"]
            case .backHome: return ["Back in \(place)", "Back home"]
            }
        }
        return clueTitles(for: facts) + plainTitles(for: facts)
    }

    private func homeAlternatives(for facts: EraFacts) -> [String] {
        let place = facts.placeNames.first
        let spare = facts.spare ?? SpareClues()

        if isOneDay(facts) {
            let weekday = facts.day?.weekday.map { Self.weekdayNames[$0 - 1] } ?? "A day"
            var titles = dayTitles(for: facts)
            if let place = facts.day?.place { titles += spare.artists.map { place + Self.with + $0 } }
            titles += spare.artists.map { weekday + Self.with + $0 }
            if let place = facts.day?.place { titles.append("\(place) in \(month(of: facts))") }
            return titles
        }
        if isFewDays(facts) {
            return spare.artists.map { "A few days" + Self.with + $0 } + [place.map { "A few days in \($0)" }].compactMap { $0 }
        }

        var titles: [String] = []
        if place != nil, facts.homeChange != nil {
            let home = title(for: facts)
            titles += spare.artists.map { home + Self.with + $0 }
        }
        let (season, across) = seasonNames(of: facts)
        let seasons = [across, season].compactMap { $0 }
        titles += clueTitles(for: facts)
        titles += spare.artists.flatMap { artist in seasons.map { $0 + Self.with + artist } }
        if let genre = spare.genrePhrase, across == nil { titles.append("\(genre) \(season.lowercased())") }
        if let visited = spare.visited, visited != place { titles += seasons.map { "\($0) and a day in \(visited)" } }
        titles += spare.songs.flatMap { song in seasons.map { $0 + Self.of(song: song) } }
        titles += plainTitles(for: facts)

        let first = month(of: facts)
        let last = Self.monthNames[calendar.component(.month, from: facts.lastPhoto) - 1]
        let months = first == last ? first : "\(first) to \(last)"
        // Two months fill a Library print without the place.
        if first != last { titles.append(months) }
        if let place { titles.append("\(months) in \(place)") }
        if first == last { titles.append("\(first) at home") }
        return titles
    }

    /// A finished home era with photos from just one day.
    private func isOneDay(_ facts: EraFacts) -> Bool {
        !facts.isCurrent && calendar.isDate(facts.start, inSameDayAs: facts.lastPhoto)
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
    private func plainTitles(for facts: EraFacts) -> [String] {
        let (season, across) = seasonNames(of: facts)
        let seasons = [across, season].compactMap { $0 }
        let inPlace = facts.placeNames.first.map { place in seasons.map { "\($0) in \(place)" } } ?? []
        return inPlace + [across ?? "\(season) at home"]
    }

    /// A season's titles that say what stood out about it, best first.
    private func clueTitles(for facts: EraFacts) -> [String] {
        let place = facts.placeNames.first
        let (season, across) = seasonNames(of: facts)
        /// How to say when it was, best first.
        let seasons = [across, season].compactMap { $0 }
        let clues = facts.season ?? SeasonFacts()

        var titles: [String] = []
        if let artist = dominantArtist(in: facts.listening) {
            titles.append(artist + Self.onRepeat)
        }
        if let artist = clues.artist {
            titles += seasons.map { $0 + Self.with + artist }
        }
        if let pace = facts.listeningPace, pace <= config.quietPace || pace >= config.loudPace {
            let title = "A \(pace <= config.quietPace ? "quiet" : "loud") \(season.lowercased())"
            if let place { titles.append("\(title) in \(place)") }
            titles.append(title)
        }
        if let genre = clues.genrePhrase, across == nil {
            titles.append("\(genre) \(season.lowercased())")
        }
        if let visited = clues.visited, visited != place {
            titles += seasons.map { $0 + Self.days(in: visited) }
        }
        if let song = clues.song {
            titles += seasons.map { $0 + Self.of(song: song) }
        }
        return titles
    }

    /// Wordings for a home era of just one day, best first: with its place,
    /// then without, in case it's unknown or its name is too long.
    private func dayTitles(for facts: EraFacts) -> [String] {
        let day = facts.day ?? DayFacts(date: facts.start, coordinate: nil, calendar: calendar, config: config)
        let weekday = day.weekday.map { Self.weekdayNames[$0 - 1] }
        let aDay = weekday.map { "A \($0)" } ?? "A day"
        let month = month(of: facts)

        var titles: [String] = []
        if let trip = day.tripName { titles.append("Home from \(trip)") }
        if let place = day.place {
            if let occasion = day.occasion { titles.append("\(occasion) in \(place)") }
            if let scene = day.scene { titles.append("\(scene.phrase) in \(place)") }
            if let artist = day.artist { titles.append(place + Self.with + artist) }
            titles.append("\(aDay) in \(place)")
        }
        if let occasion = day.occasion { titles.append(occasion) }
        if let scene = day.scene { titles.append("\(scene.phrase) in \(month)") }
        if let artist = day.artist { titles.append((weekday ?? "A day") + Self.with + artist) }
        titles.append("\(aDay) in \(month)")
        return titles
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
            return facts.kind == .trip ? "No music on this one." : "A quiet one for music."
        }
        let artists = listening.topArtists(2).map(\.artist)

        if facts.kind == .trip {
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
    /// "Mar 2026" for a trip.
    func whenLabel(for facts: EraFacts) -> String {
        let startYear = calendar.component(.year, from: facts.start)
        if facts.kind == .trip {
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
