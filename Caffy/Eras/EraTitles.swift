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

    /// The final titles, by era id. No two are the same, and neither are the
    /// names of the eras' playlists.
    ///
    /// The earliest era with a title keeps it. A later one is rethought: it
    /// gets the first of its other titles (`TemplateNarrator.alternatives`)
    /// that no era has or would have by itself. Only when none is left does it
    /// get a date.
    ///
    /// Settled titles come before all others. If two of those are the same,
    /// which only eras saved by earlier versions can be, the later one changes.
    ///
    /// A pure function, whatever order the eras were added in.
    func unique(narrator: TemplateNarrator) -> [String: String] {
        let ordered = entries.sorted { ($0.facts.start, $0.facts.id) < ($1.facts.start, $1.facts.id) }
        var result: [String: String] = [:]
        var taken = Set<String>()
        func take(_ title: String, for facts: EraFacts) -> Bool {
            let name = EraContent.playlistName(title: title, whenLabel: narrator.whenLabel(for: facts))
            let keys: Set = [EraContent.nameKey(title), EraContent.nameKey(name)]
            guard taken.isDisjoint(with: keys) else { return false }
            taken.formUnion(keys)
            result[facts.id] = title
            return true
        }

        for entry in ordered.filter(\.isSettled) + ordered.filter({ !$0.isSettled }) {
            _ = take(entry.title, for: entry.facts)
        }
        for entry in ordered where result[entry.facts.id] == nil {
            let facts = entry.facts
            if narrator.alternatives(for: facts).contains(where: { take($0, for: facts) }) { continue }
            if Detail.allCases.contains(where: { detail in
                take(Self.add(detail, to: entry.title, facts: facts, calendar: narrator.calendar, config: narrator.config), for: facts)
            }) { continue }
            // Two eras that start on the same day, with nothing else to say.
            var part = 2
            while !take(Self.add(.day, part: part, to: entry.title, facts: facts, calendar: narrator.calendar, config: narrator.config), for: facts) {
                part += 1
            }
        }
        return result
    }

    /// The eras whose saved names are the same as an earlier one's.
    static func laterDuplicates(in frozen: [FrozenEra]) -> Set<String> {
        var taken = Set<String>()
        var later = Set<String>()
        for era in frozen.sorted(by: { ($0.draft.start, $0.draft.id) < ($1.draft.start, $1.draft.id) }) {
            let keys: Set = [EraContent.nameKey(era.content.title), EraContent.nameKey(era.content.playlistName)]
            if taken.isDisjoint(with: keys) { taken.formUnion(keys) } else { later.insert(era.draft.id) }
        }
        return later
    }

    /// Whether `title` ends with the year of an era from `start` to `end`, as
    /// every title that was told apart by its date does.
    static func isDated(_ title: String, from start: Date, to end: Date, calendar: Calendar) -> Bool {
        [start, end].contains { title.hasSuffix(" \(calendar.component(.year, from: $0))") }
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
            if let spot = season.spot { entries[index].facts.season?.spot = spot }
            if let visited = season.spareVisited { entries[index].facts.spare?.visited = visited }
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

    /// The names found for a season's own places.
    struct SeasonNames: Equatable, Sendable {
        var visited: String?
        /// The name, when it was only a short visit (see `SpareClues`).
        var spareVisited: String?
        /// Where most of its photos were taken.
        var spot: String?
        /// Whether there's nothing left to look up.
        var isComplete: Bool
    }

    // MARK: - Dates

    /// What's added to a title when nothing else tells it apart, one after the
    /// other until it differs.
    private enum Detail: CaseIterable {
        /// "Spring at home 2025"
        case year
        /// "Spring at home, Sep 2025"
        case month
        /// "Spring at home, 6 Sep 2025"
        case day
    }

    private static func add(
        _ detail: Detail,
        part: Int? = nil,
        to title: String,
        facts: EraFacts,
        calendar: Calendar,
        config: EraBuildConfig
    ) -> String {
        let suffix = suffix(detail, facts: facts, calendar: calendar) + (part.map { " part \($0)" } ?? "")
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
        // A home era's title can have its spot, or the area around it.
        for place in [facts.season?.spot, facts.placeNames.first].compactMap({ $0 }) {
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
