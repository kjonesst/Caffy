import Foundation

/// Every era's title, written together so no two are the same.
///
/// The narrator writes one era's title at a time, so it can't see that another
/// spring was "Spring at home" too. This keeps what all the titles are written
/// from, and works out the final ones whenever something changes: once in the
/// pipeline, and again as places are looked up (see `UnnamedEra`).
nonisolated struct EraTitles: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        fileprivate(set) var facts: EraFacts
        /// The title by itself, before telling it apart from the others.
        fileprivate(set) var title: String
        /// The title is final, because the era froze with it. Other eras
        /// have to differ from it instead.
        fileprivate(set) var isSettled: Bool

        init(facts: EraFacts, title: String, isSettled: Bool) {
            self.facts = facts
            self.title = title
            self.isSettled = isSettled
        }
    }

    private(set) var entries: [Entry] = []

    mutating func add(_ entry: Entry) { entries.append(entry) }

    /// The final titles, by era id.
    func unique(narrator: TemplateNarrator) -> [String: String] {
        let titles = Self.disambiguate(
            entries.map(\.title), facts: entries.map(\.facts), settled: Set(entries.filter(\.isSettled).map(\.facts.id)),
            calendar: narrator.calendar, config: narrator.config
        )
        return Dictionary(zip(entries.map(\.facts.id), titles), uniquingKeysWith: { first, _ in first })
    }

    /// Writes an era's title again now that its places have been looked up.
    /// The era keeps the title it has when none of them has a name.
    ///
    /// `day` is what was found for a one-day era. Its title doesn't depend on
    /// a place, so once everything has been looked up it's written either way.
    /// `season` is the same for a season. One that froze keeps its title until
    /// then, so it isn't renamed twice.
    mutating func setPlaces(
        of eraID: String, to places: [PlaceName], home: PlaceName?, day: DayNames? = nil, season: SeasonNames? = nil,
        narrator: TemplateNarrator
    ) {
        guard let index = entries.firstIndex(where: { $0.facts.id == eraID }) else { return }
        if !places.isEmpty { entries[index].facts.setPlaces(places, home: home) }
        if let day {
            if let place = day.place { entries[index].facts.day?.place = place }
            if let trip = day.tripName { entries[index].facts.day?.tripName = trip }
            guard day.isComplete || entries[index].facts.day?.hasPlaceOrTrip == true else { return }
        } else if let season {
            if let visited = season.visited { entries[index].facts.season?.visited = visited }
            guard season.isComplete || (!entries[index].isSettled && !places.isEmpty) else { return }
        } else if places.isEmpty {
            return
        }
        entries[index].title = narrator.title(for: entries[index].facts)
        entries[index].isSettled = false
    }

    /// The names found for a one-day era.
    struct DayNames: Equatable, Sendable {
        var place: String?
        var tripName: String?
        /// Whether there's nothing left to look up.
        var isComplete: Bool
    }

    /// The name found for a season's visited place.
    struct SeasonNames: Equatable, Sendable {
        var visited: String?
        /// Whether there's nothing left to look up.
        var isComplete: Bool
    }

    // MARK: - Telling titles apart

    /// What's added to titles that are the same, one after the other until
    /// they differ.
    private enum Detail: CaseIterable {
        /// "Spring at home 2025"
        case year
        /// "Spring at home, Sep 2025"
        case month
        /// "Spring at home, 6 Sep 2025"
        case day
    }

    /// `titles` with the ones that are the same made different, in the same
    /// order. A pure function, whatever order the eras come in.
    ///
    /// Titles of `settled` eras (by id) never change. Two of those can still
    /// be the same, as can two eras that start on the same day.
    static func disambiguate(
        _ titles: [String],
        facts: [EraFacts],
        settled: Set<String> = [],
        calendar: Calendar,
        config: EraBuildConfig = .standard
    ) -> [String] {
        let open = facts.indices.filter { !settled.contains(facts[$0].id) }
        // An era that froze as "Spring at home 2025" still makes another
        // "Spring at home" take its year, so that one doesn't lose its year
        // the moment the first freezes.
        let dated = Set(facts.indices.filter { settled.contains(facts[$0].id) }.flatMap { index in
            Detail.allCases.compactMap { detail in
                let suffix = suffix(detail, facts: facts[index], calendar: calendar)
                return titles[index].hasSuffix(suffix) ? String(titles[index].dropLast(suffix.count)) : nil
            }
        })
        var result = titles
        for detail in Detail.allCases {
            let counts = Dictionary(result.map { ($0, 1) }, uniquingKeysWith: +)
            let same = open.filter { counts[result[$0], default: 0] > 1 || dated.contains(result[$0]) }
            if same.isEmpty { break }
            for index in same {
                result[index] = add(detail, to: titles[index], facts: facts[index], calendar: calendar, config: config)
            }
        }
        return result
    }

    private static func add(
        _ detail: Detail,
        to title: String,
        facts: EraFacts,
        calendar: Calendar,
        config: EraBuildConfig
    ) -> String {
        let suffix = suffix(detail, facts: facts, calendar: calendar)
        // "Spring 2025" already has its year.
        let year = self.suffix(.year, facts: facts, calendar: calendar)
        var base = title.hasSuffix(year) ? String(title.dropLast(year.count)) : title
        // "A Friday, 4 Jul 2025" rather than "A Friday in July, 4 Jul 2025".
        let month = " in \(TemplateNarrator.monthNames[calendar.component(.month, from: facts.start) - 1])"
        if facts.day != nil, detail != .year, base.hasSuffix(month) { base = String(base.dropLast(month.count)) }
        let candidates = shorter(base, facts: facts).map { $0 + suffix }
        return candidates.first { $0.count <= config.maxTitleLength } ?? candidates[candidates.count - 1]
    }

    private static func suffix(_ detail: Detail, facts: EraFacts, calendar: Calendar) -> String {
        let start = calendar.dateComponents([.year, .month, .day], from: facts.start)
        let month = "\(TemplateNarrator.shortMonthNames[start.month! - 1]) \(start.year!)"
        switch detail {
        case .year:
            // A season belongs to the year its middle is in, like in the title.
            let date = facts.kind == .home ? TemplateNarrator.middle(of: facts) : facts.start
            return " \(calendar.component(.year, from: date))"
        case .month: return ", \(month)"
        case .day: return ", \(start.day!) \(month)"
        }
    }

    /// `title`, then shorter ways to say it, to make room for a date. The last
    /// has no names in it, so it always fits.
    private static func shorter(_ title: String, facts: EraFacts) -> [String] {
        var titles = [title]
        if let day = facts.day {
            if let place = day.place {
                if title.hasSuffix(" in \(place)") { titles.append(String(title.dropLast(" in \(place)".count))) }
                titles.append(place)
            }
            return titles + ["A day"]
        }
        for ending in [TemplateNarrator.allNewMusic, TemplateNarrator.onRepeat] where title.hasSuffix(ending) {
            titles.append(String(title.dropLast(ending.count)))
        }
        if let season = facts.season {
            let endings = [
                season.artist.map { TemplateNarrator.with + $0 }, season.visited.map(TemplateNarrator.days(in:)),
                season.song.map(TemplateNarrator.of(song:))
            ]
            for ending in endings.compactMap({ $0 }) where title.hasSuffix(ending) {
                titles.append(String(title.dropLast(ending.count)))
            }
        }
        if let place = facts.placeNames.first {
            let ending = " in \(place)"
            // "Back in Sydney" is nothing without its place.
            if facts.kind == .home, facts.homeChange == nil, title.hasSuffix(ending) {
                let bare = String(title.dropLast(ending.count))
                titles += ["\(bare) at home", bare]
            }
            titles.append(place)
        }
        titles.append(facts.kind == .home ? "At home" : "Away")
        return titles
    }
}
