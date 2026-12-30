import Foundation
import os
import SwiftData
import UserNotifications

/// The parts of iOS's notification centre that scheduling needs, so tests can
/// stand in for it.
protocol NotificationCenterClient {
    func isAllowed() async -> Bool
    /// The ids of every request that hasn't been delivered yet.
    func pendingIDs() async -> [String]
    func add(_ request: UNNotificationRequest) async throws
    func removePending(_ ids: [String])
}

struct LiveNotificationCenter: NotificationCenterClient {
    private var center: UNUserNotificationCenter { .current() }

    func isAllowed() async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    func pendingIDs() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    func removePending(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

/// Schedules what `NotificationPlanner` decides, and keeps the
/// `NotificationLedger`. The app uses one, through `EraNotifications`.
final class NotificationScheduler {
    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "notifications")
    private static let ledgerKey = "notificationLedger"
    /// Whether the last subscription check that worked found none.
    private static let lapsedKey = "notificationsMusicLapsed"
    /// Every request Caffy schedules starts with this.
    static let idPrefix = "caffy."
    nonisolated static let previewPrefix = "caffy.preview."

    private let center: any NotificationCenterClient
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let loadPlaces: () async -> PlaceNames
    /// The plan in progress, so two plans never interleave.
    private var planning: Task<Void, Never>?
    /// How many times the user has opened an era since Caffy launched.
    private var openings = 0
    /// What the last plan was made from, and when.
    private var lastPlan: (basis: Basis, at: Date)?

    /// Everything that decides a plan, apart from the time. The same again
    /// soon after gives the same plan, so it isn't worked out twice.
    private struct Basis: Equatable {
        let erasVersion: UUID
        let photosReadAt: Date?
        let isAllowed: Bool
        let isLocked: Bool
        let openings: Int
    }

    /// How long a plan stands with nothing changed. Then it's made again, to
    /// count what was sent since and to look further ahead.
    private static let planLifetime: TimeInterval = 60 * 60

    init(
        center: any NotificationCenterClient = LiveNotificationCenter(),
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        loadPlaces: @escaping () async -> PlaceNames = { await PlaceNames.load() }
    ) {
        self.center = center
        self.defaults = defaults
        self.calendar = calendar
        self.loadPlaces = loadPlaces
    }

    // MARK: - Planning

    /// Works out the coming notifications and replaces the scheduled ones.
    ///
    /// - Parameters:
    ///   - photosReadAt: when a sync last read the photos (see
    ///     `LibrarySync.lastPhotoRead`), or `nil` if none has.
    ///   - music: whether Caffy may read Apple Music. Without it, or without
    ///     a subscription, every era is locked (see `MusicGate`), so nothing
    ///     is scheduled.
    ///   - erasVersion: which version of the eras is saved (see
    ///     `LibrarySync.erasVersion`), so a plan nothing has changed since is
    ///     left as it is. `nil` always plans.
    func replan(
        context: ModelContext, photosReadAt: Date?, music: MusicAccess, library: MusicLibraryAccess,
        erasVersion: UUID? = nil, now: Date = .now
    ) async {
        let previous = planning
        let task = Task {
            await previous?.value
            await planNow(
                container: context.container, photosReadAt: photosReadAt,
                isLocked: isLocked(music: music, library: library), erasVersion: erasVersion, now: now
            )
        }
        planning = task
        await task.value
    }

    private func planNow(
        container: ModelContainer, photosReadAt: Date?, isLocked: Bool, erasVersion: UUID?, now: Date
    ) async {
        let isAllowed = await center.isAllowed()
        // Taken before anything is read, so a change made meanwhile counts as
        // one since this plan.
        let basis = erasVersion.map {
            Basis(erasVersion: $0, photosReadAt: photosReadAt, isAllowed: isAllowed, isLocked: isLocked, openings: openings)
        }
        // A negative time means the clock was set back, so that says nothing.
        if let basis, let lastPlan, lastPlan.basis == basis,
           (0..<Self.planLifetime).contains(now.timeIntervalSince(lastPlan.at)) {
            return
        }
        lastPlan = nil

        let places = await loadPlaces()
        let planner = NotificationPlanner(calendar: calendar, now: now, photosReadAt: photosReadAt ?? .distantPast)
        // Read even when nothing may be sent, to notice eras closing. Read
        // again if an era is opened meanwhile: opening one notes whether it
        // has closed, which what was read may be too old to say.
        var inputs: NotificationInputs
        var openingsRead: Int
        repeat {
            openingsRead = openings
            inputs = await NotificationInputs.read(
                from: container, planner: planner, places: places, openCounts: EraVisits.counts()
            )
        } while openings != openingsRead
        let pending = await center.pendingIDs()
            .filter { $0.hasPrefix(Self.idPrefix) && !$0.hasPrefix(Self.previewPrefix) }

        // Nothing waits between loading the ledger and saving it, so an era
        // opened while the above was waiting is in it, and one opened later
        // changes what's saved here (see `noteOpened`).
        var ledger = loadLedger(now: now)
        ledger.settle(now: now)
        inputs.noteHomeEras(in: &ledger, now: now)
        let planned = isAllowed && !isLocked
            ? planner.plan(eras: inputs.eras, memories: inputs.memories, usualHour: inputs.usualHour, ledger: ledger)
            : []
        ledger.scheduled = planned.map { .init(key: $0.key, date: $0.date) }
        saveLedger(ledger)
        center.removePending(pending)

        var isComplete = true
        for notification in planned where isScheduled(notification.key, now: now) {
            let id = Self.idPrefix + notification.key
            do {
                try await center.add(Self.request(for: notification, id: id, calendar: calendar))
                // Its era was opened while iOS was adding it.
                if !isScheduled(notification.key, now: now) { center.removePending([id]) }
            } catch {
                Self.logger.error("Scheduling \(notification.key, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                isComplete = false
                // So it doesn't count as sent.
                var ledger = loadLedger(now: now)
                ledger.scheduled.removeAll { $0.key == notification.key }
                saveLedger(ledger)
            }
        }
        // One that iOS refused is tried again next time.
        if isComplete, let basis { lastPlan = (basis, now) }
        Self.logger.info("Planned \(planned.count) notifications")
    }

    private func isScheduled(_ key: String, now: Date) -> Bool {
        loadLedger(now: now).scheduled.contains { $0.key == key }
    }

    /// `MusicGate`, except that when the subscription couldn't be checked
    /// (say, offline, or Caffy has only just launched), the last answer
    /// stands. The app opens then, but a notification can't be taken back.
    private func isLocked(music: MusicAccess, library: MusicLibraryAccess) -> Bool {
        guard music == .authorized else { return true }
        if library == .unknown { return defaults.bool(forKey: Self.lapsedKey) }
        let isLocked = MusicGate.isLocked(music: music, library: library)
        defaults.set(isLocked, forKey: Self.lapsedKey)
        return isLocked
    }

    static func request(
        for notification: NotificationPlanner.Planned, id: String, calendar: Calendar
    ) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.threadIdentifier = notification.kind.rawValue
        content.userInfo = [NotificationRouter.eraIDKey: notification.eraID]
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: notification.date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }

    // MARK: - Opening

    /// Records that the user opened an era, and cancels what was about to
    /// announce it.
    func noteOpened(_ era: Era, now: Date = .now) {
        guard !era.isSample, let id = era.eraID else { return }
        openings += 1
        var ledger = loadLedger(now: now)
        // It may have closed since the last plan. Noted first, so this
        // opening counts as after it.
        if era.kind == .home { ledger.noteHomeEra(id, isOpen: era.isCurrent, now: now) }
        let cancelled = ledger.noteOpened(id, now: now)
        saveLedger(ledger)
        if !cancelled.isEmpty { center.removePending(cancelled.map { Self.idPrefix + $0 }) }
    }

    // MARK: - Ledger

    func loadLedger(now: Date) -> NotificationLedger {
        if let data = defaults.data(forKey: Self.ledgerKey),
           let ledger = try? JSONDecoder().decode(NotificationLedger.self, from: data) {
            return ledger
        }
        return .new(now: now)
    }

    private func saveLedger(_ ledger: NotificationLedger) {
        guard let data = try? JSONEncoder().encode(ledger) else { return }
        defaults.set(data, forKey: Self.ledgerKey)
    }
}

/// What the planner needs, read from the saved eras.
nonisolated struct NotificationInputs: Sendable {
    var eras: [NotificationPlanner.EraSummary] = []
    var memories: [NotificationPlanner.Memory] = []
    var usualHour = NotificationPlanner.defaultHour

    /// Reads every era and moment off the main actor, in a context of its
    /// own, so a plan never holds up the screen.
    ///
    /// - Parameters:
    ///   - places: names for the eras' and photos' places.
    ///   - openCounts: how often each era has been opened (see `EraVisits`).
    ///   - everyMemory: include photos from any day of the year, not only the
    ///     days the planner looks ahead to.
    @concurrent
    static func read(
        from container: ModelContainer, planner: NotificationPlanner, places: PlaceNames,
        openCounts: [String: Int], everyMemory: Bool = false
    ) async -> NotificationInputs {
        // Named, so it outlives the eras read from it.
        let context = ModelContext(container)
        return NotificationInputs(
            eras: savedEras(in: context), planner: planner, places: places,
            openCounts: openCounts, everyMemory: everyMemory
        )
    }

    /// Every saved era, with its moments read at the same time. Moments read
    /// later, one era after another, crash SwiftData if a sync deletes them
    /// in between.
    static func savedEras(in context: ModelContext) -> [Era] {
        var descriptor = FetchDescriptor<Era>()
        descriptor.relationshipKeyPathsForPrefetching = [\.moments]
        return (try? context.fetch(descriptor)) ?? []
    }

    init(
        eras saved: [Era], planner: NotificationPlanner, places: PlaceNames,
        openCounts: [String: Int], everyMemory: Bool = false
    ) {
        let all = saved.filter { !$0.isSample }
        let memoryDays = planner.memoryDays
        var photoDates: [Date] = []
        // Photos without a place can count as home during a trip, so only
        // ones with a place say the user is back.
        let lastAtHome = all.lazy.filter { $0.kind == .home }
            .flatMap(\.moments)
            .filter { $0.latitude != nil }
            .map(\.date).max()

        for era in all {
            guard let id = era.eraID else { continue }
            let moments = era.moments
            photoDates += moments.map(\.date)

            let newest = moments.max { $0.date < $1.date }
            let lastPhoto = newest.map { $0.endDate ?? $0.date } ?? era.startDate
            eras.append(.init(
                id: id, kind: era.kind, title: era.title, placeName: era.mainPlaceName(in: places),
                start: era.startDate, end: era.endDate, lastPhoto: lastPhoto,
                // Counted when a sync saved its songs, so no playlist is
                // built here; only eras never counted build theirs.
                songCount: era.songCount ?? era.songs.count,
                isBackHome: era.kind == .trip && lastAtHome.map { $0 > lastPhoto } ?? false
            ))

            for moment in moments where everyMemory || memoryDays.contains(MonthDay(moment.date, calendar: planner.calendar)) {
                guard !moment.songsAreLoose, let song = moment.songs?.first else { continue }
                memories.append(.init(
                    eraID: id, date: moment.date, placeName: Self.placeName(of: moment, in: places),
                    songTitle: song.title, artist: song.artist, openCount: openCounts[id] ?? 0
                ))
            }
        }
        usualHour = planner.usualHour(of: photoDates)
    }

    /// Tells `ledger` which home eras are still going, and fills in when it
    /// noticed the others had closed.
    mutating func noteHomeEras(in ledger: inout NotificationLedger, now: Date) {
        for index in eras.indices {
            let era = eras[index]
            if era.kind == .home { ledger.noteHomeEra(era.id, isOpen: era.end == nil, now: now) }
            eras[index].closedAt = ledger.closed[era.id]
        }
    }

    /// Where a photo was taken, by the nearest named place.
    private static func placeName(of moment: Moment, in places: PlaceNames) -> String? {
        if let latitude = moment.latitude, let longitude = moment.longitude,
           let name = places.name(at: Coordinate(latitude: latitude, longitude: longitude)) {
            return name.locality
        }
        return moment.place?.name
    }
}
