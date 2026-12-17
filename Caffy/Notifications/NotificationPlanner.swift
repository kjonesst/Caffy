import Foundation

/// Decides which notifications Caffy sends, and when.
///
/// iOS only delivers local notifications that were scheduled in advance, so
/// each time Caffy plans, it works out the next `horizon` of notifications
/// and replaces whatever was scheduled before. A plain value with no iOS in
/// it, so every rule can be tested.
///
/// Three kinds, each speaking to the moment rather than to Caffy:
/// - a trip has a soundtrack, the evening after its last photo
/// - a home era has closed, that evening
/// - on this day, a song from a photo one or more years ago, at the hour the
///   user usually takes photos
///
/// The rules: at most one a day, none in the first two days after Caffy is
/// first used, nothing about an era the user has already opened, nothing
/// about an era with no songs, and never a plain "come back".
nonisolated struct NotificationPlanner {
    /// One era, as the planner needs it.
    struct EraSummary: Equatable, Sendable {
        let id: String
        let kind: EraKind
        let title: String
        /// The era's main place, if its photos say.
        let placeName: String?
        let start: Date
        /// `nil` for the era the user is living through now.
        let end: Date?
        /// When the era's last photo was taken.
        let lastPhoto: Date
        /// How many songs its playlist has.
        let songCount: Int
    }

    /// A photo with a song playing near it, for "on this day".
    struct Memory: Equatable, Sendable {
        let eraID: String
        let date: Date
        let placeName: String?
        let songTitle: String
        let artist: String
        /// How often the user has opened this memory's era (see `EraVisits`).
        var openCount = 0
    }

    enum Kind: String, Codable, Sendable, Comparable {
        case newTrip
        case eraClosed
        case onThisDay

        /// Lower goes first when two want the same day.
        var priority: Int {
            switch self {
            case .newTrip: 0
            case .eraClosed: 1
            case .onThisDay: 2
            }
        }

        static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.priority < rhs.priority }
    }

    /// A notification to schedule.
    struct Planned: Equatable, Sendable {
        /// Says what it's about, so the same thing is never sent twice:
        /// "newTrip:<era id>", "eraClosed:<era id>" or "onThisDay:<yyyy-MM-dd>".
        let key: String
        let kind: Kind
        /// The era a tap opens.
        let eraID: String
        let date: Date
        let title: String
        let body: String
    }

    // MARK: - Rules

    /// How far ahead notifications are scheduled. Someone who stops opening
    /// Caffy gets nothing once this runs out.
    static let horizon: TimeInterval = 7 * 86_400
    /// No notifications this soon after Caffy is first used.
    static let gracePeriod: TimeInterval = 48 * 3_600
    /// Never scheduled sooner than this, so nothing arrives as the user leaves.
    static let leadTime: TimeInterval = 15 * 60
    /// A trip is announced only if its last photo is this recent.
    static let tripRecency: TimeInterval = 7 * 86_400
    /// A home era's close is announced only if it ended this recently.
    static let closeRecency: TimeInterval = 14 * 86_400
    /// The least time between two trip notifications' last photo and the
    /// notification, so it doesn't arrive while the user is still out.
    static let afterLastPhoto: TimeInterval = 2 * 3_600
    /// The least number of days between two "on this day" notifications.
    static let onThisDaySpacing = 3
    /// When trip and closed-era notifications arrive: 7:30 in the evening.
    static let eveningHour = 19
    static let eveningMinute = 30
    /// "On this day" arrives at the user's usual photo hour, kept within these.
    static let earliestHour = 10
    static let latestHour = 20
    /// The hour used when there are no photos to learn from.
    static let defaultHour = 18

    let calendar: Calendar
    let now: Date

    // MARK: - Planning

    /// The notifications to schedule now, soonest first.
    ///
    /// - Parameters:
    ///   - eras: recent eras (older ones are ignored anyway).
    ///   - memories: photos with a song playing near them.
    ///   - usualHour: the hour the user usually takes photos (see `usualHour(of:)`).
    ///   - ledger: what's been sent and opened before.
    func plan(eras: [EraSummary], memories: [Memory], usualHour: Int, ledger: NotificationLedger) -> [Planned] {
        let earliest = max(now.addingTimeInterval(Self.leadTime), ledger.firstUsed.addingTimeInterval(Self.gracePeriod))
        let latest = now.addingTimeInterval(Self.horizon)
        guard earliest < latest else { return [] }

        let sent = Set(ledger.delivered.map(\.key))
        var usedDays = Set(ledger.delivered.map { day(of: $0.date) })
        var planned: [Planned] = []

        // Eras first, in priority order, each moved to the next free evening
        // if its own is taken.
        for candidate in eraCandidates(eras, sent: sent, ledger: ledger) {
            var slot = evening(onOrAfter: max(candidate.notBefore, earliest))
            while usedDays.contains(day(of: slot)) {
                slot = evening(onOrAfter: calendar.date(byAdding: .day, value: 1, to: day(of: slot))!)
            }
            guard slot <= latest else { continue }
            usedDays.insert(day(of: slot))
            planned.append(candidate.planned(at: slot))
        }

        // Then "on this day", on days still free, spaced apart.
        var lastOnThisDay = ledger.delivered.filter { $0.key.hasPrefix(Kind.onThisDay.rawValue) }.map(\.date).max()
        let hour = min(max(usualHour, Self.earliestHour), Self.latestHour)
        var today = day(of: now)
        while today <= latest {
            defer { today = calendar.date(byAdding: .day, value: 1, to: today)! }
            let time = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: today)!
            guard time >= earliest, time <= latest, !usedDays.contains(today) else { continue }
            let key = Self.onThisDayKey(today, calendar: calendar)
            guard !sent.contains(key) else { continue }
            if let last = lastOnThisDay, daysBetween(last, today) < Self.onThisDaySpacing { continue }
            guard let memory = memory(for: today, in: memories) else { continue }
            let years = calendar.component(.year, from: today) - calendar.component(.year, from: memory.date)
            usedDays.insert(today)
            lastOnThisDay = time
            planned.append(Planned(
                key: key, kind: .onThisDay, eraID: memory.eraID, date: time,
                title: NotificationCopy.onThisDayTitle(years: years),
                body: NotificationCopy.onThisDayBody(place: memory.placeName, song: memory.songTitle, artist: memory.artist)
            ))
        }

        return planned.sorted { $0.date < $1.date }
    }

    /// The hour of the day the user most often takes photos, or
    /// `defaultHour` with none. Ties go to the later hour.
    func usualHour(of photoDates: [Date]) -> Int {
        let hours = photoDates.map { calendar.component(.hour, from: $0) }
        let counts = Dictionary(hours.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? Self.defaultHour
    }

    /// The days whose "on this day" memories the planner can use: today and
    /// the rest of the horizon, as month and day. Lets the caller skip
    /// every other photo.
    var memoryDays: Set<MonthDay> {
        var days: Set<MonthDay> = []
        var date = day(of: now)
        let latest = now.addingTimeInterval(Self.horizon)
        while date <= latest {
            days.insert(MonthDay(date, calendar: calendar))
            date = calendar.date(byAdding: .day, value: 1, to: date)!
        }
        return days
    }

    /// Whether an era is recent enough that the planner could announce it,
    /// so the caller only counts the songs of those.
    func mightAnnounce(kind: EraKind, end: Date?, lastPhoto: Date) -> Bool {
        switch kind {
        case .trip: now.timeIntervalSince(lastPhoto) <= Self.tripRecency
        case .home: end.map { now.timeIntervalSince($0) <= Self.closeRecency && $0 <= now } ?? false
        }
    }

    // MARK: - Eras

    private struct EraCandidate {
        let summary: EraSummary
        let kind: Kind
        /// The notification can't come before this.
        let notBefore: Date

        func planned(at date: Date) -> Planned {
            switch kind {
            case .newTrip:
                Planned(
                    key: "\(Kind.newTrip.rawValue):\(summary.id)", kind: kind, eraID: summary.id, date: date,
                    title: NotificationCopy.newTripTitle(title: summary.title, place: summary.placeName),
                    body: NotificationCopy.newTripBody(songs: summary.songCount, days: days)
                )
            case .eraClosed, .onThisDay:
                Planned(
                    key: "\(Kind.eraClosed.rawValue):\(summary.id)", kind: .eraClosed, eraID: summary.id, date: date,
                    title: summary.title,
                    body: NotificationCopy.eraClosedBody(songs: summary.songCount)
                )
            }
        }

        /// Calendar days the trip covered, counting both ends.
        var days: Int = 1
    }

    private func eraCandidates(_ eras: [EraSummary], sent: Set<String>, ledger: NotificationLedger) -> [EraCandidate] {
        var candidates: [EraCandidate] = []
        for era in eras where era.songCount > 0 && mightAnnounce(kind: era.kind, end: era.end, lastPhoto: era.lastPhoto) {
            switch era.kind {
            case .trip:
                guard !sent.contains("\(Kind.newTrip.rawValue):\(era.id)"), ledger.opened[era.id] == nil else { continue }
                var candidate = EraCandidate(
                    summary: era, kind: .newTrip, notBefore: era.lastPhoto.addingTimeInterval(Self.afterLastPhoto)
                )
                candidate.days = daysBetween(era.start, era.lastPhoto) + 1
                candidates.append(candidate)
            case .home:
                guard let end = era.end, !sent.contains("\(Kind.eraClosed.rawValue):\(era.id)") else { continue }
                // Opened since it closed: the user has seen it.
                if let opened = ledger.opened[era.id], opened >= end { continue }
                candidates.append(EraCandidate(summary: era, kind: .eraClosed, notBefore: end))
            }
        }
        // Trips before closed eras; within a kind, the most recent first.
        return candidates.sorted {
            ($0.kind, $1.summary.lastPhoto, $0.summary.id) < ($1.kind, $0.summary.lastPhoto, $1.summary.id)
        }
    }

    // MARK: - On this day

    /// The memory for `day`: a photo from the same month and day in an
    /// earlier year. The era the user opens most wins, then the most recent
    /// year, then the earliest photo that day.
    private func memory(for day: Date, in memories: [Memory]) -> Memory? {
        let target = MonthDay(day, calendar: calendar)
        let year = calendar.component(.year, from: day)
        return memories
            .filter { MonthDay($0.date, calendar: calendar) == target && calendar.component(.year, from: $0.date) < year }
            .min { a, b in
                if a.openCount != b.openCount { return a.openCount > b.openCount }
                let (yearA, yearB) = (calendar.component(.year, from: a.date), calendar.component(.year, from: b.date))
                return yearA != yearB ? yearA > yearB : a.date < b.date
            }
    }

    static func onThisDayKey(_ day: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "\(Kind.onThisDay.rawValue):%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: - Dates

    private func day(of date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    private func daysBetween(_ from: Date, _ to: Date) -> Int {
        calendar.dateComponents([.day], from: day(of: from), to: day(of: to)).day ?? 0
    }

    /// The first 7:30 pm at or after `date`.
    private func evening(onOrAfter date: Date) -> Date {
        let sameDay = calendar.date(bySettingHour: Self.eveningHour, minute: Self.eveningMinute, second: 0, of: date)!
        if sameDay >= date { return sameDay }
        let next = calendar.date(byAdding: .day, value: 1, to: day(of: date))!
        return calendar.date(bySettingHour: Self.eveningHour, minute: Self.eveningMinute, second: 0, of: next)!
    }
}

/// A month and day, without the year, for matching "on this day".
nonisolated struct MonthDay: Hashable, Sendable {
    let month: Int
    let day: Int

    init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.month, .day], from: date)
        month = parts.month ?? 0
        day = parts.day ?? 0
    }
}

/// What Caffy remembers about its notifications between plans, kept on the
/// device: when it was first used, what's been sent, what's scheduled, and
/// when each era was last opened.
nonisolated struct NotificationLedger: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        let key: String
        let date: Date
    }

    /// When Caffy first planned notifications, which starts the grace period.
    var firstUsed: Date
    /// Notifications whose time has passed, so they count as sent.
    var delivered: [Entry] = []
    /// Notifications scheduled by the last plan.
    var scheduled: [Entry] = []
    /// When each era (by id) was last opened.
    var opened: [String: Date] = [:]

    /// Sent notifications are forgotten after this. Longer than any
    /// recency rule, so nothing can be sent twice.
    static let memory: TimeInterval = 60 * 86_400

    /// Counts scheduled notifications whose time has passed as sent, drops
    /// the rest (the next plan replaces them), and forgets old ones.
    mutating func settle(now: Date) {
        delivered += scheduled.filter { $0.date <= now }
        scheduled = []
        delivered.removeAll { now.timeIntervalSince($0.date) > Self.memory }
    }
}

/// The words of Caffy's notifications. English only, like era titles.
nonisolated enum NotificationCopy {
    static func newTripTitle(title: String, place: String?) -> String {
        if let place { return "Your \(place) trip has a soundtrack" }
        return "\(title) has a soundtrack"
    }

    static func newTripBody(songs: Int, days: Int) -> String {
        let span = days <= 1 ? "that day" : "those \(days) days"
        return "\(count(songs, "song")) from \(span), with your photos."
    }

    static func eraClosedBody(songs: Int) -> String {
        "That chapter's closed. Here's what it sounded like: \(count(songs, "song"))."
    }

    static func onThisDayTitle(years: Int) -> String {
        years == 1 ? "A year ago today" : "\(years) years ago today"
    }

    static func onThisDayBody(place: String?, song: String, artist: String) -> String {
        if let place { return "You were in \(place), playing \(song) by \(artist)." }
        return "You were playing \(song) by \(artist)."
    }

    private static func count(_ n: Int, _ noun: String) -> String {
        n == 1 ? "1 \(noun)" : "\(n) \(noun)s"
    }
}
