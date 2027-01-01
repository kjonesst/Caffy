import Foundation

/// Where the user has been, day by day: the spots everyday life happens in,
/// and every stay away from home.
///
/// Home (`HomeTimeline`) only says which city someone lives in. This says what
/// their life there looks like, so `EraSegmenter` can tell a new suburb from
/// the old one, a partner's flat from a trip, and a day out from a usual day.
///
/// Made from the whole library, frozen eras included, and a pure function of
/// it. What makes a place familiar is only ever earlier visits, so a trip or
/// an outing doesn't stop being an era because of where the user goes next.
/// The one exception is a place that turns out to be a main part of life, such
/// as a new flat (see `everydaySpots(around:)`).
nonisolated struct PlaceHistory: Sendable {
    /// One run of photos away from home, overnight or not.
    struct Stay: Equatable, Sendable {
        let start: Date
        let end: Date
        /// How many times it passed `EraBuildConfig.overnightCutoffHour`.
        let nights: Int
        /// Its main place. `nil` when none of its photos has a location.
        let place: Coordinate?
        /// Whether nearly all of it was spent there.
        let isOnePlace: Bool
        /// Home at the time.
        let home: Coordinate?
    }

    /// Somewhere within a suburb, over some stretch of days.
    struct Spot: Equatable, Sendable {
        /// The middle of its photos in that stretch.
        let centre: Coordinate
        /// How many days had photos there.
        let days: Int
        /// The share of all the days with located photos.
        let share: Double
    }

    private struct Point: Sendable {
        /// Days since `firstDay`.
        let day: Int
        let coordinate: Coordinate
        /// Which spot it's grouped with. Only used to gather nearby photos.
        let spot: Int
    }

    private let config: EraBuildConfig
    private let calendar: Calendar
    private let firstDay: Date
    /// Oldest first.
    private let stays: [Stay]
    /// Every located moment outside trips, oldest first.
    private let points: [Point]

    init(_ moments: [PhotoMoment], home: HomeTimeline, now: Date, calendar: Calendar, config: EraBuildConfig = .standard) {
        self.config = config
        self.calendar = calendar
        let sorted = EraSegmenter.usable(moments, now: now, config: config)
        let runs = EraSegmenter.awayRuns(in: sorted, home: home, config: config)
        let stays = runs.map { Stay($0.map { sorted[$0] }, home: home, calendar: calendar, config: config) }
        self.stays = stays

        var inTrip = Array(repeating: false, count: sorted.count)
        for (run, stay) in zip(runs, stays) where stay.nights > 0 && Self.isTrip(stay, after: stays, config: config) {
            for index in run { inTrip[index] = true }
        }

        let firstDay = sorted.first.map { calendar.startOfDay(for: $0.start) } ?? .distantPast
        self.firstDay = firstDay
        var centres: [Coordinate] = []
        var points: [Point] = []
        for index in sorted.indices where !inTrip[index] {
            guard let coordinate = sorted[index].coordinate else { continue }
            let spot: Int
            if let known = centres.firstIndex(where: { $0.isWithin(config.spotRadius, of: coordinate) }) {
                spot = known
            } else {
                spot = centres.count
                centres.append(coordinate)
            }
            points.append(Point(
                day: Self.dayIndex(of: calendar.startOfDay(for: sorted[index].start), from: firstDay),
                coordinate: coordinate, spot: spot
            ))
        }
        self.points = points
    }

    // MARK: - Trips

    /// Whether an overnight stay stands out enough to be an era of its own,
    /// rather than part of life at home.
    ///
    /// - A short stay somewhere the user has kept staying lately, such as a
    ///   partner's or their parents', isn't a trip however far it is.
    /// - Otherwise distance, nights and novelty each add to a score. Any one
    ///   of them can carry it: two weeks near home, one night far away, or
    ///   one night nearby in a new place. A night nearby somewhere the user
    ///   has just been has none.
    func isTrip(_ stay: Stay) -> Bool {
        Self.isTrip(stay, after: stays, config: config)
    }

    private static func isTrip(_ stay: Stay, after stays: [Stay], config: EraBuildConfig) -> Bool {
        guard let place = stay.place, let home = stay.home, stay.isOnePlace else { return true }
        let earlier = stays.filter { other in
            other.start < stay.start && other.end >= stay.start.addingTimeInterval(-config.noveltyWindow)
                && other.place.map { $0.distance(to: place) <= config.placeClusterRadius } ?? false
        }
        if stay.nights <= config.familiarMaxNights {
            let since = stay.start.addingTimeInterval(-config.familiarWindow)
            let recent = earlier.count { $0.nights > 0 && $0.end >= since }
            if recent >= config.familiarMinStays { return false }
        }
        let distance = min(1, home.distance(to: place) / config.farTripDistance)
        let nights = min(1, Double(stay.nights) / Double(config.longTripNights))
        let novelty = 1 / Double(1 + earlier.count)
        let score = config.tripDistanceWeight * distance + config.tripNightsWeight * nights + config.tripNoveltyWeight * novelty
        return score >= config.minTripScore
    }

    // MARK: - Everyday life

    /// The spots that were part of everyday life around `date`: ones with
    /// photos on at least `everydayMinDays` days in the `everydayWindow`
    /// before it, or that hold at least `everydayMainShare` of the days either
    /// side of it. The second is for a new flat, which is everyday life from
    /// the first day, before it has any past.
    func everydaySpots(around date: Date) -> [Coordinate] {
        let day = Self.dayIndex(of: calendar.startOfDay(for: date), from: firstDay)
        let window = Int((config.everydayWindow / Self.day).rounded())
        let usual = spots(in: (day - window)..<day).filter { $0.days >= config.everydayMinDays }
        let main = spots(in: (day - window / 2)..<(day + window / 2 + 1))
            .filter { $0.days >= config.everydayMinDays && $0.share >= config.everydayMainShare }
        return (usual + main).map(\.centre)
    }

    /// How much the places of everyday life changed between two stretches of
    /// local days, from 0 (the same ones) to 1 (none in common).
    ///
    /// Only regular spots count, so an evening somewhere new is no change: the
    /// result is the average of how much of life before was at regular spots
    /// that are gone, and how much of life after is at ones that are new.
    /// Too few days with photos on either side count as no change, and so does
    /// a change under `minPlaceChange`.
    func change(from before: Range<Date>, to after: Range<Date>) -> Double {
        let before = days(before)
        let after = days(after)
        let old = spots(in: before)
        let new = spots(in: after)
        guard locatedDays(in: before) >= config.placeChangeMinDays, locatedDays(in: after) >= config.placeChangeMinDays else { return 0 }
        let gone = lost(old, in: after)
        let arrived = lost(new, in: before)
        let change = (gone + arrived) / 2
        return change >= config.minPlaceChange ? change : 0
    }

    /// The share of days spent at the regular ones of `spots` that are all but
    /// missing from `days`.
    private func lost(_ spots: [Spot], in days: Range<Int>) -> Double {
        let total = Double(locatedDays(in: days))
        let share = spots
            .filter { $0.days >= config.regularSpotMinDays && $0.share >= config.regularSpotMinShare }
            .filter { Double(daysNear($0.centre, in: days)) / total <= $0.share * config.goneSpotShare }
            .reduce(0) { $0 + $1.share }
        // One day can be in two spots.
        return min(1, share)
    }

    // MARK: - Days

    private static let day: TimeInterval = 24 * 60 * 60

    /// Rounded, like `HomeInference`'s, because some days don't start at midnight.
    private static func dayIndex(of day: Date, from first: Date) -> Int {
        Int((day.timeIntervalSince(first) / Self.day).rounded())
    }

    private func days(_ range: Range<Date>) -> Range<Int> {
        let low = Self.dayIndex(of: range.lowerBound, from: firstDay)
        return low..<max(low, Self.dayIndex(of: range.upperBound, from: firstDay))
    }

    private func points(in days: Range<Int>) -> ArraySlice<Point> {
        points[firstPoint(from: days.lowerBound)..<firstPoint(from: days.upperBound)]
    }

    private func firstPoint(from day: Int) -> Int {
        var low = 0
        var high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].day < day { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private func locatedDays(in days: Range<Int>) -> Int {
        var count = 0
        var last: Int?
        for point in points(in: days) where point.day != last {
            count += 1
            last = point.day
        }
        return count
    }

    private func daysNear(_ centre: Coordinate, in days: Range<Int>) -> Int {
        var count = 0
        var last: Int?
        for point in points(in: days) where point.day != last && point.coordinate.isWithin(config.spotRadius, of: centre) {
            count += 1
            last = point.day
        }
        return count
    }

    /// The spots with photos on `days`, in the order they were first seen.
    private func spots(in days: Range<Int>) -> [Spot] {
        struct Sum {
            var latitude = 0.0
            var longitude = 0.0
            var points = 0.0
            var days = 0
            var last: Int?
        }
        var sums: [Int: Sum] = [:]
        for point in points(in: days) {
            var sum = sums[point.spot] ?? Sum()
            sum.latitude += point.coordinate.latitude
            sum.longitude += point.coordinate.longitude
            sum.points += 1
            if sum.last != point.day { sum.days += 1 }
            sum.last = point.day
            sums[point.spot] = sum
        }
        let total = Double(locatedDays(in: days))
        return sums.sorted { $0.key < $1.key }.map { _, sum in
            Spot(
                centre: Coordinate(latitude: sum.latitude / sum.points, longitude: sum.longitude / sum.points),
                days: sum.days, share: Double(sum.days) / total
            )
        }
    }
}

nonisolated extension PlaceHistory.Stay {
    /// A stay from its moments, oldest first.
    init(_ moments: [PhotoMoment], home: HomeTimeline, calendar: Calendar, config: EraBuildConfig) {
        let first = moments[0]
        let last = moments[moments.count - 1]
        start = first.start
        end = last.end
        nights = EraSegmenter.nights(from: first.start, to: last.end, calendar: calendar, config: config)
        let place = EraSegmenter.destination(of: moments, home: home)
        self.place = place
        let coordinates = moments.compactMap(\.coordinate)
        let there = place.map { place in coordinates.count { $0.distance(to: place) <= config.placeClusterRadius } } ?? 0
        isOnePlace = Double(there) >= Double(coordinates.count) * config.onePlaceShare
        self.home = home.home(on: first.start)?.centre
    }
}

nonisolated extension Coordinate {
    /// Whether `other` is at most `metres` away, for distances within a city.
    ///
    /// Treats the ground as flat, which is right to well under 1% at that
    /// scale and many times faster than `distance(to:)`. Comparing every
    /// photo in a library with its neighbours needs that.
    func isWithin(_ metres: Double, of other: Coordinate) -> Bool {
        let metresPerDegree = 111_195.0
        let north = (latitude - other.latitude) * metresPerDegree
        guard abs(north) <= metres else { return false }
        let degrees = (longitude - other.longitude).remainder(dividingBy: 360)
        let east = degrees * metresPerDegree * cos(latitude * .pi / 180)
        return north * north + east * east <= metres * metres
    }
}
