import Foundation

/// Splits moments into eras: overnight trips, days out, and season-sized
/// stretches of life at home around them.
///
/// A pure function: the same moments, home timeline and `now` always give
/// the same eras.
///
/// 1. **Label** each moment home or away using the home timeline. A moment
///    without a location takes the label of the nearest located moment within
///    `unlocatedInheritWindow`. Otherwise nothing is known about it, and it
///    goes with whatever is around it.
/// 2. **Trips:** each run of away moments (split where two are more than
///    `maxTripGap` apart, or `maxFarTripGap` for one faraway place) that
///    crosses `overnightCutoffHour` becomes a trip era, if it stands out
///    enough (`PlaceHistory.isTrip`). One that doesn't stays in the home era.
/// 3. **Outings:** a stretch of one day spent away from every everyday spot,
///    with enough photos and music to say something, becomes an outing era,
///    whether it's across town or a day trip. Others stay in the home era.
/// 4. **Home stretches:** the remaining moments, cut wherever there's a gap
///    of at least `longGap` with no photos at all, or home moved. Trips and
///    outings sit inside a home era's dates without breaking it.
/// 5. **Soft cuts** keep home eras season-sized. Every change of day between
///    two home moments is a candidate, scored by the photo gap, by how much
///    the music changed (`musicWindow` either side, trips and outings left
///    out) and by how much everyday places did (`placeWindow` either side).
///    A candidate scoring at least `strongCutScore` is cut when both sides
///    stay at least `minEraLength` long. Then any era still longer than
///    `maxEraLength` is cut at its best candidate, preferring one that
///    leaves the earlier part near `targetEraLength`.
nonisolated enum EraSegmenter {
    /// `places` is where the user has been over the whole library, which can
    /// go back further than `moments`. Made from `moments` when left out.
    static func segment(
        _ moments: [PhotoMoment],
        plays: [ListeningEvent] = [],
        home: HomeTimeline,
        places: PlaceHistory? = nil,
        now: Date,
        calendar: Calendar,
        config: EraBuildConfig = .standard
    ) -> [EraDraft] {
        let sorted = usable(moments, now: now, config: config)
        guard !sorted.isEmpty else { return [] }
        let places = places ?? PlaceHistory(sorted, home: home, now: now, calendar: calendar, config: config)

        var tripRuns: [[Int]] = []
        // Moments in an era of their own, and ones that can't be an outing.
        var isApart = Array(repeating: false, count: sorted.count)
        var isOvernight = isApart
        for run in awayRuns(in: sorted, home: home, config: config) {
            let stay = PlaceHistory.Stay(run.map { sorted[$0] }, home: home, calendar: calendar, config: config)
            guard stay.nights > 0 else { continue }
            let isTrip = places.isTrip(stay)
            if isTrip { tripRuns.append(run) }
            for index in run {
                isApart[index] = isTrip
                isOvernight[index] = true
            }
        }
        let outingRuns = outings(in: sorted, excluding: isOvernight, plays: plays, places: places, calendar: calendar, config: config)
        for index in outingRuns.joined() { isApart[index] = true }

        // Number the stretches between long gaps, counting every moment.
        var gapGroup = Array(repeating: 0, count: sorted.count)
        for index in sorted.indices.dropFirst() {
            let gap = sorted[index].start.timeIntervalSince(sorted[index - 1].end)
            gapGroup[index] = gapGroup[index - 1] + (gap >= config.longGap ? 1 : 0)
        }

        let latest = sorted.last!
        var drafts: [EraDraft] = []

        for run in tripRuns {
            let tripMoments = run.map { sorted[$0] }
            let isLatest = tripMoments.last == latest
            drafts.append(EraDraft(
                id: tripMoments[0].id,
                kind: .trip,
                momentIDs: tripMoments.map(\.id),
                start: tripMoments[0].start,
                end: isLatest && now.timeIntervalSince(latest.end) < config.currentTripWindow ? nil : tripMoments.last!.end,
                centre: destination(of: tripMoments, home: home),
                startReason: .trip
            ))
        }

        for run in outingRuns {
            let outing = run.map { sorted[$0] }
            drafts.append(EraDraft(
                id: outing[0].id,
                kind: .outing,
                momentIDs: outing.map(\.id),
                start: outing[0].start,
                end: outing.last!.end,
                centre: MomentGrouper.representativeCoordinate(of: outing.compactMap(\.coordinate)),
                startReason: .outing
            ))
        }

        let apartTimes = (tripRuns + outingRuns).map { DateInterval(start: sorted[$0.first!].start, end: sorted[$0.last!].end) }
        let music = MusicIndex(plays, excluding: apartTimes, calendar: calendar)
        let homeEras = homeStretches(in: sorted, isApart: isApart, gapGroup: gapGroup, home: home)
            .flatMap { softCuts($0, moments: sorted, music: music, places: places, calendar: calendar, config: config) }

        for (position, stretch) in homeEras.enumerated() {
            let stretchMoments = stretch.indices.map { sorted[$0] }
            let first = stretchMoments[0]
            let last = stretchMoments.last!
            let isCurrent = position == homeEras.count - 1 && now.timeIntervalSince(last.end) < config.longGap
            drafts.append(EraDraft(
                id: first.id,
                kind: .home,
                momentIDs: stretchMoments.map(\.id),
                start: first.start,
                end: isCurrent ? nil : last.end,
                centre: home.home(on: first.start)?.centre
                    ?? MomentGrouper.representativeCoordinate(of: stretchMoments.compactMap(\.coordinate)),
                startReason: stretch.reason
            ))
        }

        return drafts.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    // MARK: - Labels

    /// The moments eras are made from, oldest first: all but the ones dated
    /// too far in the future.
    static func usable(_ moments: [PhotoMoment], now: Date, config: EraBuildConfig) -> [PhotoMoment] {
        let latestAllowed = now.addingTimeInterval(config.futureTolerance)
        return moments
            .filter { $0.start <= latestAllowed }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// Whether each moment (in time order) is away from home, or `nil` when
    /// there's no telling.
    private static func awayLabels(of moments: [PhotoMoment], home: HomeTimeline, config: EraBuildConfig) -> [Bool?] {
        let located: [Bool?] = moments.map { moment in
            moment.coordinate.map { !home.isHome($0, on: moment.start) }
        }

        // The nearest located moment before and after each one.
        var previous = Array<Int?>(repeating: nil, count: moments.count)
        var next = Array<Int?>(repeating: nil, count: moments.count)
        var lastSeen: Int?
        for index in moments.indices {
            previous[index] = lastSeen
            if located[index] != nil { lastSeen = index }
        }
        lastSeen = nil
        for index in moments.indices.reversed() {
            next[index] = lastSeen
            if located[index] != nil { lastSeen = index }
        }

        return moments.indices.map { index in
            if let label = located[index] { return label }
            let moment = moments[index]
            let before = previous[index].map { (index: $0, gap: moment.start.timeIntervalSince(moments[$0].end)) }
            let after = next[index].map { (index: $0, gap: moments[$0].start.timeIntervalSince(moment.end)) }
            // The nearer neighbour wins; the earlier one wins a tie.
            let nearest = [before, after]
                .compactMap { $0 }
                .filter { $0.gap <= config.unlocatedInheritWindow }
                .min { $0.gap < $1.gap }
            return nearest.flatMap { located[$0.index] }
        }
    }

    /// Runs of consecutive away moments, as indexes into `moments`. A run
    /// splits where two away moments are too far apart in time (`isSameTrip`).
    /// A moment that could be anywhere never splits one: it joins the run it's
    /// in the middle of, and otherwise counts as home.
    static func awayRuns(in moments: [PhotoMoment], home: HomeTimeline, config: EraBuildConfig) -> [[Int]] {
        let isAway = awayLabels(of: moments, home: home, config: config)
        var runs: [[Int]] = []
        var current: [Int] = []
        /// Moments that could be anywhere, since the last one in `current`.
        var unknown: [Int] = []
        /// The last located moment in `current`.
        var lastPlace: PhotoMoment?
        func endRun() {
            if !current.isEmpty { runs.append(current) }
            current = []
            unknown = []
            lastPlace = nil
        }

        for index in moments.indices {
            switch isAway[index] {
            case false?: endRun()
            case nil: unknown.append(index)
            case true?:
                if let last = current.last {
                    if isSameTrip(moments[last], lastPlace, moments[index], home: home, config: config) {
                        current += unknown
                    } else {
                        endRun()
                    }
                }
                unknown = []
                current.append(index)
                if moments[index].coordinate != nil { lastPlace = moments[index] }
            }
        }
        endRun()
        return runs
    }

    /// Whether two away moments with no home photo between belong to one trip.
    /// `place` is the last located moment up to `last`.
    private static func isSameTrip(
        _ last: PhotoMoment, _ place: PhotoMoment?, _ next: PhotoMoment, home: HomeTimeline, config: EraBuildConfig
    ) -> Bool {
        let gap = next.start.timeIntervalSince(last.end)
        if gap <= config.maxTripGap { return true }
        guard gap <= config.maxFarTripGap, let there = place?.coordinate, let here = next.coordinate,
              let home = home.home(on: next.start)?.centre
        else { return false }
        return here.distance(to: there) <= config.placeClusterRadius && here.distance(to: home) >= config.farTripDistance
    }

    /// How many times the overnight cutoff hour (04:00 by default) passes, in
    /// local time, after `start` and up to `end`.
    static func nights(from start: Date, to end: Date, calendar: Calendar, config: EraBuildConfig) -> Int {
        let cutoff = DateComponents(hour: config.overnightCutoffHour, minute: 0, second: 0)
        var nights = 0
        var date = start
        while let next = calendar.nextDate(after: date, matching: cutoff, matchingPolicy: .nextTime), next <= end {
            nights += 1
            date = next
        }
        return nights
    }

    /// The trip's main place: the cluster with the most moments (the first
    /// visited wins a tie), or the middle of its photos when none of them
    /// is in a cluster. `nil` when no photo has a location.
    static func destination(of moments: [PhotoMoment], home: HomeTimeline) -> Coordinate? {
        let coordinates = moments.compactMap(\.coordinate)
        var counts: [Int: Int] = [:]
        var firstSeen: [Int: Int] = [:]
        for (position, coordinate) in coordinates.enumerated() {
            guard let cluster = home.cluster(containing: coordinate) else { continue }
            counts[cluster.id, default: 0] += 1
            if firstSeen[cluster.id] == nil { firstSeen[cluster.id] = position }
        }
        if let main = counts.min(by: { ($1.value, firstSeen[$0.key]!) < ($0.value, firstSeen[$1.key]!) }) {
            return home.clusters[main.key].centre
        }
        return MomentGrouper.representativeCoordinate(of: coordinates)
    }

    // MARK: - Outings

    /// Stretches of one day spent away from everyday life, as indexes into
    /// `moments`. A day ends at the overnight cutoff hour, so a night out is
    /// one outing. `excluded` moments are on a stay overnight.
    private static func outings(
        in moments: [PhotoMoment], excluding excluded: [Bool], plays: [ListeningEvent],
        places: PlaceHistory, calendar: Calendar, config: EraBuildConfig
    ) -> [[Int]] {
        guard !plays.isEmpty else { return [] }
        let cutoff = TimeInterval(config.overnightCutoffHour * 60 * 60)
        var days: [(day: Date, indices: [Int])] = []
        for index in moments.indices where !excluded[index] {
            let day = calendar.startOfDay(for: moments[index].start.addingTimeInterval(-cutoff))
            if let last = days.last, last.day == day, last.indices.last == index - 1 {
                days[days.count - 1].indices.append(index)
            } else {
                days.append((day, [index]))
            }
        }

        /// Whether there are enough photos, over long enough, to be an outing.
        func isLongEnough(_ run: [Int]) -> Bool {
            guard let first = run.first, let last = run.last else { return false }
            return run.reduce(0) { $0 + moments[$1].photoIDs.count } >= config.outingMinPhotos
                && moments[last].end.timeIntervalSince(moments[first].start) >= config.outingMinLength
        }

        // Sorting every play is only worth it once a day could be one.
        lazy var playIndex = PlayIndex(plays.filter(\.isMatchable))
        var outings: [[Int]] = []
        for (day, indices) in days where isLongEnough(indices) {
            let everyday = places.everydaySpots(around: day)
            // Too little is known about everyday life to say what's out of it.
            guard !everyday.isEmpty else { continue }

            // Runs of moments away from all of them. One without a location
            // joins the run it's in the middle of.
            var runs: [[Int]] = [[]]
            var unknown: [Int] = []
            for index in indices {
                guard let coordinate = moments[index].coordinate else {
                    unknown.append(index)
                    continue
                }
                if everyday.contains(where: { $0.isWithin(config.outingMinDistance, of: coordinate) }) {
                    runs.append([])
                } else {
                    if !runs[runs.count - 1].isEmpty { runs[runs.count - 1] += unknown }
                    runs[runs.count - 1].append(index)
                }
                unknown = []
            }
            outings += runs.filter { run in
                guard isLongEnough(run) else { return false }
                let music = MusicMatcher.totalWeight(
                    from: moments[run[0]].start, to: moments[run[run.count - 1]].end, in: playIndex, config: config
                )
                return music >= config.outingMinPlays
            }
        }
        return outings
    }

    // MARK: - Home stretches

    private struct Stretch {
        var indices: [Int]
        let reason: EraBoundaryReason
    }

    /// The moments outside trips and outings, split at long gaps and moves.
    private static func homeStretches(in moments: [PhotoMoment], isApart: [Bool], gapGroup: [Int], home: HomeTimeline) -> [Stretch] {
        var stretches: [Stretch] = []
        var previous: (index: Int, homeID: Int?)?

        for index in moments.indices where !isApart[index] {
            let homeID = home.home(on: moments[index].start)?.id
            if let previous {
                if homeID != previous.homeID {
                    stretches.append(Stretch(indices: [index], reason: .homeChange))
                } else if gapGroup[index] != gapGroup[previous.index] {
                    stretches.append(Stretch(indices: [index], reason: .longGap))
                } else {
                    stretches[stretches.count - 1].indices.append(index)
                }
            } else {
                stretches.append(Stretch(indices: [index], reason: .firstMoment))
            }
            previous = (index, homeID)
        }
        return stretches
    }

    // MARK: - Soft cuts

    /// Splits one home stretch into season-sized eras. See the type's
    /// description for the rules.
    private static func softCuts(
        _ stretch: Stretch,
        moments: [PhotoMoment],
        music: MusicIndex,
        places: PlaceHistory,
        calendar: Calendar,
        config: EraBuildConfig
    ) -> [Stretch] {
        let indices = stretch.indices
        guard indices.count > 1 else { return [stretch] }
        func start(_ position: Int) -> Date { moments[indices[position]].start }
        func end(_ position: Int) -> Date { moments[indices[position]].end }

        // A candidate cut at `position` starts a new era with that moment.
        struct Candidate {
            let position: Int
            let score: Double
            /// Why it would be cut, if it's for a change.
            let reason: EraBoundaryReason
        }
        // Music is compared over whole local days: the window's worth of days
        // up to and including the day of the last moment before the cut, and
        // from the day of the first moment after it.
        //
        // Calendar maths is slow, so the window edges step whole days of
        // seconds from a known midnight instead. A local day is 23 to 25
        // hours long, so an edge two hours before a midnight, or twelve hours
        // after one, always lands on the right side of it.
        let day: TimeInterval = 24 * 60 * 60
        let windowDays = max(1, Int((config.musicWindow / day).rounded()))
        let reachBack = Double(windowDays - 1) * day
        let placeReach = Double(max(1, Int((config.placeWindow / day).rounded()))) * day
        let localDays = indices.map { calendar.startOfDay(for: moments[$0].start) }

        var candidates: [Candidate] = []
        for position in 1..<indices.count where localDays[position] != localDays[position - 1] {
            let gap = start(position).timeIntervalSince(end(position - 1))
            let lastDayBefore = localDays[position - 1]
            let firstDayAfter = localDays[position]
            let before = music.profile(
                fromDay: lastDayBefore.addingTimeInterval(-reachBack - 2 * 60 * 60),
                toDay: lastDayBefore.addingTimeInterval(12 * 60 * 60)
            )
            let after = music.profile(
                fromDay: firstDayAfter.addingTimeInterval(-2 * 60 * 60),
                toDay: firstDayAfter.addingTimeInterval(reachBack + 12 * 60 * 60)
            )
            let enoughMusic = before.playCount >= config.musicMinPlays && after.playCount >= config.musicMinPlays
            let change = enoughMusic ? before.distance(to: after) : 0
            // Only this stretch's days: before it could be another city.
            let moved = places.change(
                from: max(localDays[0], lastDayBefore.addingTimeInterval(day - placeReach))..<lastDayBefore.addingTimeInterval(day),
                to: firstDayAfter..<min(localDays[localDays.count - 1].addingTimeInterval(day), firstDayAfter.addingTimeInterval(placeReach))
            )
            let fromMusic = config.musicChangeWeight * change
            let fromPlaces = config.placeChangeWeight * moved
            candidates.append(Candidate(
                position: position, score: config.gapWeight * min(1, gap / config.longGap) + fromMusic + fromPlaces,
                reason: fromPlaces > fromMusic ? .placeChange : .musicChange
            ))
        }

        var cuts: [Int: EraBoundaryReason] = [:]
        /// The era a cut at `position` would split, as the positions of its
        /// first moment and one past its last.
        func piece(around position: Int) -> (low: Int, high: Int) {
            let low = cuts.keys.filter { $0 < position }.max() ?? 0
            let high = cuts.keys.filter { $0 > position }.min() ?? indices.count
            return (low, high)
        }
        /// How long each side would be after cutting `low..<high` at `position`.
        func sides(cutting position: Int, low: Int, high: Int) -> (before: TimeInterval, after: TimeInterval) {
            (end(position - 1).timeIntervalSince(start(low)), end(high - 1).timeIntervalSince(start(position)))
        }

        // Clear changes in music or places, strongest first.
        let strongest = candidates
            .filter { $0.score >= config.strongCutScore }
            .sorted { ($1.score, $0.position) < ($0.score, $1.position) }
        for candidate in strongest {
            let (low, high) = piece(around: candidate.position)
            let (before, after) = sides(cutting: candidate.position, low: low, high: high)
            if before >= config.minEraLength && after >= config.minEraLength {
                cuts[candidate.position] = candidate.reason
            }
        }

        // Then eras that are still too long, oldest first.
        var cutMade = true
        while cutMade {
            cutMade = false
            let starts = [0] + cuts.keys.sorted()
            for (number, low) in starts.enumerated() {
                let high = number + 1 < starts.count ? starts[number + 1] : indices.count
                guard end(high - 1).timeIntervalSince(start(low)) > config.maxEraLength else { continue }

                let best = candidates
                    .filter { $0.position > low && $0.position < high }
                    .compactMap { candidate -> (position: Int, value: Double)? in
                        let (before, after) = sides(cutting: candidate.position, low: low, high: high)
                        guard before >= config.minEraLength, after >= config.minEraLength else { return nil }
                        let closeness = 1 - min(1, abs(before - config.targetEraLength) / config.targetEraLength)
                        return (candidate.position, candidate.score + config.targetLengthWeight * closeness)
                    }
                    .min { ($1.value, $0.position) < ($0.value, $1.position) }
                if let best {
                    cuts[best.position] = .maxLength
                    cutMade = true
                    break
                }
            }
        }

        let bounds = [0] + cuts.keys.sorted() + [indices.count]
        return zip(bounds, bounds.dropFirst()).map { low, high in
            Stretch(indices: Array(indices[low..<high]), reason: low == 0 ? stretch.reason : cuts[low]!)
        }
    }
}

/// Plays added up per local day, leaving out trips and outings, for quickly
/// summing up the listening either side of a candidate cut.
private nonisolated struct MusicIndex {
    /// One local day's plays (by start time) per artist and genre.
    private struct Day {
        let start: Date
        var plays = 0
        var artists: [String: Int] = [:]
        var genres: [String: Int] = [:]
    }

    /// Days with at least one play, oldest first.
    private let days: [Day]

    init(_ events: [ListeningEvent], excluding apart: [DateInterval], calendar: Calendar) {
        // Trips and outings never overlap, so both lists can be walked once, side by side.
        let sortedApart = apart.sorted { $0.start < $1.start }
        var kept: [ListeningEvent] = []
        var position = 0
        for play in events.sorted(by: { ($0.interval.start, $0.song.id) < ($1.interval.start, $1.song.id) }) {
            let time = play.interval.start
            while position < sortedApart.count, sortedApart[position].end < time {
                position += 1
            }
            if position < sortedApart.count, sortedApart[position].start <= time {
                continue
            }
            kept.append(play)
        }

        // The plays are in time order, so a new day only needs working out
        // when a play starts past the end of the current one.
        var days: [Day] = []
        var dayEnd: Date?
        for play in kept {
            if dayEnd.map({ play.interval.start >= $0 }) ?? true {
                let start = calendar.startOfDay(for: play.interval.start)
                days.append(Day(start: start))
                dayEnd = calendar.date(byAdding: .day, value: 1, to: start)!
            }
            days[days.count - 1].plays += 1
            days[days.count - 1].artists[play.song.artist, default: 0] += 1
            if let genre = play.song.genre {
                days[days.count - 1].genres[genre, default: 0] += 1
            }
        }
        self.days = days
    }

    /// The listening on the local days whose midnight is at or after `first`
    /// and before `end`.
    func profile(fromDay first: Date, toDay end: Date) -> ListeningProfile {
        var plays = 0
        var artists: [String: Int] = [:]
        var genres: [String: Int] = [:]
        var index = firstIndex(startingAtOrAfter: first)
        while index < days.count, days[index].start < end {
            plays += days[index].plays
            artists.merge(days[index].artists, uniquingKeysWith: +)
            genres.merge(days[index].genres, uniquingKeysWith: +)
            index += 1
        }
        return ListeningProfile(playCount: plays, artistPlays: artists, genrePlays: genres)
    }

    private func firstIndex(startingAtOrAfter date: Date) -> Int {
        var low = 0
        var high = days.count
        while low < high {
            let middle = (low + high) / 2
            if days[middle].start < date {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
