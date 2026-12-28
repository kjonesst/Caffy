import Foundation

/// Decides which notifications Caffy sends, and when.
///
/// iOS only delivers local notifications that were scheduled in advance, so
/// each time Caffy plans, it works out the coming notifications and replaces
/// whatever was scheduled before. A plain value with no iOS in it, so every
/// rule can be tested.
///
/// Four kinds, each speaking to the moment rather than to Caffy:
/// - the first playlist is ready, once, as onboarding promises
/// - a trip has a soundtrack, the evening after it has surely ended
/// - a home era has closed, the evening after Caffy notices
/// - on this day, a song from a photo one or more years ago, at the hour the
///   user usually takes photos
///
/// The rules: at most one a day, none in the first two days after Caffy is
/// first used (except the first playlist), nothing about an era the user has
/// already opened, nothing about an era with no songs, and never a plain
/// "come back".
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
        /// When Caffy first noticed a home era had closed (see
        /// `NotificationLedger.closed`). `nil` counts from its last photo.
        var closedAt: Date?
        /// Whether a photo was taken at home after this trip, so no new
        /// photo can join it.
        var isBackHome = false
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
        case firstPlaylist
        case newTrip
        case eraClosed
        case onThisDay

        /// Lower goes first when two want the same day.
        var priority: Int {
            switch self {
            case .firstPlaylist: 0
            case .newTrip: 1
            case .eraClosed: 2
            case .onThisDay: 3
            }
        }

        /// The key of this kind's notification about an era.
        func key(era id: String) -> String { "\(rawValue):\(id)" }

        static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.priority < rhs.priority }
    }

    /// A notification to schedule.
    struct Planned: Equatable, Sendable {
        /// Says what it's about, so the same thing is never sent twice:
        /// "onThisDay:<yyyy-MM-dd>", or the kind and an era's id, such as
        /// "newTrip:<era id>".
        let key: String
        let kind: Kind
        /// The era a tap opens.
        let eraID: String
        let date: Date
        let title: String
        let body: String
    }

    // MARK: - Rules

    /// How far ahead notifications about eras are scheduled.
    static let horizon: TimeInterval = 7 * 86_400
    /// How far ahead "on this day" is scheduled. Its dates are fixed, so
    /// someone who stops opening Caffy still hears from it this long.
    static let onThisDayHorizon: TimeInterval = 30 * 86_400
    /// No notifications this soon after Caffy is first used, except about
    /// the first playlist.
    static let gracePeriod: TimeInterval = 48 * 3_600
    /// Never scheduled sooner than this, so nothing arrives as the user leaves.
    static let leadTime: TimeInterval = 15 * 60
    /// A trip has ended once there have been no new photos away from home for
    /// this long. A later one would start a separate trip (see
    /// `EraSegmenter`), so by then the trip has all its photos.
    static let tripGap = EraBuildConfig.standard.maxTripGap
    /// A trip is announced only if it ended (`tripGap` after its last photo)
    /// this recently.
    static let tripRecency: TimeInterval = 7 * 86_400
    /// A home era's close is announced only if Caffy noticed it this
    /// recently. Not counted from its last photo: an era closes three weeks
    /// or more after that.
    static let closeRecency: TimeInterval = 14 * 86_400
    /// The least number of days between two "on this day" notifications.
    static let onThisDaySpacing = 3
    /// When trip and closed-era notifications arrive: 7:30 in the evening.
    static let eveningHour = 19
    static let eveningMinute = 30
    /// "On this day" arrives at the user's usual photo hour, kept within
    /// these. So is the first playlist, which otherwise arrives right away.
    static let earliestHour = 10
    static let latestHour = 20
    /// The hour used when there are no photos to learn from.
    static let defaultHour = 18

    let calendar: Calendar
    let now: Date
    /// When the eras were last brought in step with the photo library. No
    /// photos for a while only says a trip has ended if Caffy has looked.
    let photosReadAt: Date

    init(calendar: Calendar, now: Date, photosReadAt: Date? = nil) {
        self.calendar = calendar
        self.now = now
        self.photosReadAt = photosReadAt ?? now
    }

    // MARK: - Planning

    /// The notifications to schedule now, soonest first.
    ///
    /// - Parameters:
    ///   - eras: recent eras (older ones are ignored anyway).
    ///   - memories: photos with a song playing near them.
    ///   - usualHour: the hour the user usually takes photos (see `usualHour(of:)`).
    ///   - ledger: what's been sent and opened before.
    func plan(eras: [EraSummary], memories: [Memory], usualHour: Int, ledger: NotificationLedger) -> [Planned] {
        let soonest = now.addingTimeInterval(Self.leadTime)
        let earliest = max(soonest, ledger.firstUsed.addingTimeInterval(Self.gracePeriod))
        let latest = now.addingTimeInterval(Self.horizon)

        let sent = Set(ledger.delivered.map(\.key))
        var usedDays = Set(ledger.delivered.map { day(of: $0.date) })
        var planned: [Planned] = []

        // The first playlist goes before anything else, quiet days or not.
        let first = firstPlaylist(in: eras, ledger: ledger)
        if let first {
            var slot = daytime(onOrAfter: soonest)
            while usedDays.contains(day(of: slot)) {
                slot = daytime(onOrAfter: calendar.date(byAdding: .day, value: 1, to: day(of: slot))!)
            }
            usedDays.insert(day(of: slot))
            planned.append(Planned(
                key: Kind.firstPlaylist.key(era: first.id), kind: .firstPlaylist, eraID: first.id, date: slot,
                title: NotificationCopy.firstPlaylistTitle,
                body: NotificationCopy.firstPlaylistBody(title: first.title, songs: first.songCount)
            ))
        }

        // Then eras, in priority order, each moved to the next free evening
        // if its own is taken. The first playlist's era has just had its own.
        for candidate in eraCandidates(eras, sent: sent, ledger: ledger) where candidate.summary.id != first?.id {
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
        let latestOnThisDay = now.addingTimeInterval(Self.onThisDayHorizon)
        var today = day(of: now)
        while today <= latestOnThisDay {
            defer { today = calendar.date(byAdding: .day, value: 1, to: today)! }
            let time = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: today)!
            guard time >= earliest, time <= latestOnThisDay, !usedDays.contains(today) else { continue }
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
    /// the rest of `onThisDayHorizon`, as month and day. Lets the caller skip
    /// every other photo.
    var memoryDays: Set<MonthDay> {
        var days: Set<MonthDay> = []
        var date = day(of: now)
        let latest = now.addingTimeInterval(Self.onThisDayHorizon)
        while date <= latest {
            days.insert(MonthDay(date, calendar: calendar))
            date = calendar.date(byAdding: .day, value: 1, to: date)!
        }
        return days
    }

    /// Whether an era ended recently enough that the planner could announce
    /// it, so the caller only counts the songs of those.
    ///
    /// - Parameters:
    ///   - closedAt: see `EraSummary.closedAt`.
    ///   - isBackHome: see `EraSummary.isBackHome`.
    func mightAnnounce(kind: EraKind, end: Date?, lastPhoto: Date, closedAt: Date?, isBackHome: Bool) -> Bool {
        switch kind {
        case .trip:
            hasEnded(tripWithLastPhoto: lastPhoto, isBackHome: isBackHome)
                && now.timeIntervalSince(lastPhoto) <= Self.tripGap + Self.tripRecency
        case .home:
            end.map { end in
                let closed = closedAt ?? end
                return closed <= now && now.timeIntervalSince(closed) <= Self.closeRecency
            } ?? false
        }
    }

    /// Whether a trip has all the photos it will get. Even then it's only
    /// announced `tripGap` after its last photo, but back home that can be
    /// scheduled ahead, without Caffy having to run again.
    private func hasEnded(tripWithLastPhoto lastPhoto: Date, isBackHome: Bool) -> Bool {
        isBackHome || photosReadAt.timeIntervalSince(lastPhoto) >= Self.tripGap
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
                    key: Kind.newTrip.key(era: summary.id), kind: kind, eraID: summary.id, date: date,
                    title: NotificationCopy.newTripTitle(title: summary.title, place: summary.placeName),
                    body: NotificationCopy.newTripBody(songs: summary.songCount, days: days)
                )
            case .eraClosed, .firstPlaylist, .onThisDay:
                Planned(
                    key: Kind.eraClosed.key(era: summary.id), kind: .eraClosed, eraID: summary.id, date: date,
                    title: summary.title,
                    body: NotificationCopy.eraClosedBody(songs: summary.songCount)
                )
            }
        }

        /// Calendar days the trip covered, counting both ends.
        var days: Int = 1
    }

    private func mightAnnounce(_ era: EraSummary) -> Bool {
        mightAnnounce(kind: era.kind, end: era.end, lastPhoto: era.lastPhoto, closedAt: era.closedAt, isBackHome: era.isBackHome)
    }

    /// The era to announce as the first playlist, if that's still to come:
    /// the newest with songs, unless it's a trip that's still going.
    private func firstPlaylist(in eras: [EraSummary], ledger: NotificationLedger) -> EraSummary? {
        guard ledger.awaitsFirstPlaylist else { return nil }
        return eras
            .filter { $0.songCount > 0 && ($0.kind == .home || hasEnded(tripWithLastPhoto: $0.lastPhoto, isBackHome: $0.isBackHome)) }
            .max { ($0.lastPhoto, $0.id) < ($1.lastPhoto, $1.id) }
    }

    private func eraCandidates(_ eras: [EraSummary], sent: Set<String>, ledger: NotificationLedger) -> [EraCandidate] {
        var candidates: [EraCandidate] = []
        for era in eras where era.songCount > 0 && mightAnnounce(era) && !ledger.hasSeen(era) {
            switch era.kind {
            case .trip:
                guard !sent.contains(Kind.newTrip.key(era: era.id)), !sent.contains(Kind.firstPlaylist.key(era: era.id)) else { continue }
                var candidate = EraCandidate(
                    summary: era, kind: .newTrip, notBefore: era.lastPhoto.addingTimeInterval(Self.tripGap)
                )
                candidate.days = daysBetween(era.start, era.lastPhoto) + 1
                candidates.append(candidate)
            case .home:
                guard let closed = era.closedAt ?? era.end, !sent.contains(Kind.eraClosed.key(era: era.id)) else { continue }
                // Announced as the first playlist since it closed.
                let firstKey = Kind.firstPlaylist.key(era: era.id)
                if ledger.delivered.contains(where: { $0.key == firstKey && $0.date >= closed }) { continue }
                candidates.append(EraCandidate(summary: era, kind: .eraClosed, notBefore: closed))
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

    /// The first whole minute at or after `date` in the daytime, between
    /// `earliestHour` and the end of `latestHour`.
    private func daytime(onOrAfter date: Date) -> Date {
        let minute = Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
        let hour = calendar.component(.hour, from: minute)
        if (Self.earliestHour...Self.latestHour).contains(hour) { return minute }
        let morning = hour < Self.earliestHour ? minute : calendar.date(byAdding: .day, value: 1, to: day(of: minute))!
        return calendar.date(bySettingHour: Self.earliestHour, minute: 0, second: 0, of: morning)!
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
/// when each era was last opened or closed.
nonisolated struct NotificationLedger: Codable, Equatable, Sendable {
    typealias Kind = NotificationPlanner.Kind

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
    /// The home eras (by id) that were still going when Caffy last looked.
    var openHomeEras: Set<String> = []
    /// When Caffy first noticed that a home era it had seen going had closed.
    ///
    /// Only those: eras that had already closed when Caffy first saw them,
    /// such as all of a new user's past, or old photos imported later, aren't
    /// news.
    var closed: [String: Date] = [:]
    /// The first playlist hasn't been announced or opened yet. Only true for
    /// people new to Caffy (see `new(now:)`).
    var awaitsFirstPlaylist = false

    /// Sent notifications are forgotten after this. Longer than any
    /// recency rule, so nothing can be sent twice.
    static let memory: TimeInterval = 60 * 86_400

    /// For someone who has just started using Caffy.
    static func new(now: Date) -> NotificationLedger {
        NotificationLedger(firstUsed: now, awaitsFirstPlaylist: true)
    }

    /// Counts scheduled notifications whose time has passed as sent, drops
    /// the rest (the next plan replaces them), and forgets old ones.
    mutating func settle(now: Date) {
        delivered += scheduled.filter { $0.date <= now }
        scheduled = []
        if delivered.contains(where: { $0.key.hasPrefix(Kind.firstPlaylist.rawValue) }) { awaitsFirstPlaylist = false }
        delivered.removeAll { now.timeIntervalSince($0.date) > Self.memory }
        closed = closed.filter { now.timeIntervalSince($0.value) <= Self.memory }
    }

    /// Notes whether a home era is still going, and when it stopped.
    mutating func noteHomeEra(_ id: String, isOpen: Bool, now: Date) {
        if isOpen {
            openHomeEras.insert(id)
            closed[id] = nil
        } else if openHomeEras.remove(id) != nil {
            closed[id] = now
        }
    }

    /// Notes that the user opened an era, and takes what's scheduled about
    /// it off the plan. Returns the keys of those, to cancel them.
    mutating func noteOpened(_ id: String, now: Date) -> [String] {
        opened[id] = now
        awaitsFirstPlaylist = false
        let cancelled = scheduled.filter { entry in
            entry.date > now && (
                entry.key == Kind.newTrip.key(era: id) || entry.key == Kind.eraClosed.key(era: id)
                    || entry.key.hasPrefix(Kind.firstPlaylist.rawValue)
            )
        }
        scheduled.removeAll(where: cancelled.contains)
        return cancelled.map(\.key)
    }

    /// Whether the user has opened an era since it ended. Opening a trip
    /// that's still going, or a home era before it closed, doesn't count.
    func hasSeen(_ era: NotificationPlanner.EraSummary) -> Bool {
        guard let opened = opened[era.id] else { return false }
        switch era.kind {
        case .trip: return opened >= era.lastPhoto
        case .home: return (era.closedAt ?? era.end).map { opened >= $0 } ?? false
        }
    }
}

nonisolated extension NotificationLedger {
    /// Fields added later are missing from ledgers saved before them. In an
    /// extension, so the memberwise initializer stays.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        firstUsed = try values.decode(Date.self, forKey: .firstUsed)
        delivered = try values.decodeIfPresent([Entry].self, forKey: .delivered) ?? []
        scheduled = try values.decodeIfPresent([Entry].self, forKey: .scheduled) ?? []
        opened = try values.decodeIfPresent([String: Date].self, forKey: .opened) ?? [:]
        openHomeEras = try values.decodeIfPresent(Set<String>.self, forKey: .openHomeEras) ?? []
        closed = try values.decodeIfPresent([String: Date].self, forKey: .closed) ?? [:]
        awaitsFirstPlaylist = try values.decodeIfPresent(Bool.self, forKey: .awaitsFirstPlaylist) ?? false
    }
}

/// The words of Caffy's notifications. English only, like era titles.
nonisolated enum NotificationCopy {
    static let firstPlaylistTitle = "Your first playlist is ready"

    static func firstPlaylistBody(title: String, songs: Int) -> String {
        "\(title): \(count(songs, "song")), with your photos."
    }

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
