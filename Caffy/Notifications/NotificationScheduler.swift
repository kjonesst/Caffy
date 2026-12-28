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
    func replan(
        context: ModelContext, photosReadAt: Date?, music: MusicAccess, library: MusicLibraryAccess, now: Date = .now
    ) async {
        let previous = planning
        let task = Task {
            await previous?.value
            await planNow(
                context: context, photosReadAt: photosReadAt, isLocked: isLocked(music: music, library: library), now: now
            )
        }
        planning = task
        await task.value
    }

    private func planNow(context: ModelContext, photosReadAt: Date?, isLocked: Bool, now: Date) async {
        let places = await loadPlaces()
        let isAllowed = await center.isAllowed()
        let pending = await center.pendingIDs()
            .filter { $0.hasPrefix(Self.idPrefix) && !$0.hasPrefix(Self.previewPrefix) }

        // Nothing waits between loading the ledger and saving it, so an era
        // opened while the above was waiting is in it, and one opened later
        // changes what's saved here (see `noteOpened`).
        var ledger = loadLedger(now: now)
        ledger.settle(now: now)
        let planner = NotificationPlanner(calendar: calendar, now: now, photosReadAt: photosReadAt ?? .distantPast)
        // Read even when nothing may be sent, to notice eras closing.
        let inputs = NotificationInputs(context: context, planner: planner, places: places, ledger: &ledger)
        let planned = isAllowed && !isLocked
            ? planner.plan(eras: inputs.eras, memories: inputs.memories, usualHour: inputs.usualHour, ledger: ledger)
            : []
        ledger.scheduled = planned.map { .init(key: $0.key, date: $0.date) }
        saveLedger(ledger)
        center.removePending(pending)

        for notification in planned where isScheduled(notification.key, now: now) {
            let id = Self.idPrefix + notification.key
            do {
                try await center.add(Self.request(for: notification, id: id, calendar: calendar))
                // Its era was opened while iOS was adding it.
                if !isScheduled(notification.key, now: now) { center.removePending([id]) }
            } catch {
                Self.logger.error("Scheduling \(notification.key, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                // So it doesn't count as sent.
                var ledger = loadLedger(now: now)
                ledger.scheduled.removeAll { $0.key == notification.key }
                saveLedger(ledger)
            }
        }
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
struct NotificationInputs {
    var eras: [NotificationPlanner.EraSummary] = []
    var memories: [NotificationPlanner.Memory] = []
    var usualHour = NotificationPlanner.defaultHour

    /// - Parameter places: names for the eras' and photos' places.
    /// - Parameter ledger: told which home eras are still going, and says
    ///   when the others closed.
    /// - Parameter everyEra: summarise every era, not only those the planner
    ///   could announce. Counting songs is the slow part.
    init(
        context: ModelContext, planner: NotificationPlanner, places: PlaceNames,
        ledger: inout NotificationLedger, everyEra: Bool = false
    ) {
        let all = ((try? context.fetch(FetchDescriptor<Era>())) ?? []).filter { $0.isLive && !$0.isSample }
        // The first playlist can be any era's.
        let summarisesAll = everyEra || ledger.awaitsFirstPlaylist
        let memoryDays = planner.memoryDays
        let openCounts = EraVisits.counts()
        var photoDates: [Date] = []
        // Photos without a place can count as home during a trip, so only
        // ones with a place say the user is back.
        let lastAtHome = all.lazy.filter { $0.kind == .home }
            .flatMap(\.moments)
            .filter { $0.isLive && $0.latitude != nil }
            .map(\.date).max()

        for era in all {
            guard let id = era.eraID else { continue }
            if era.kind == .home { ledger.noteHomeEra(id, isOpen: era.isCurrent, now: planner.now) }
            let moments = era.moments.filter(\.isLive)
            photoDates += moments.map(\.date)

            let newest = moments.max { $0.date < $1.date }
            let lastPhoto = newest.map { $0.endDate ?? $0.date } ?? era.startDate
            let closedAt = ledger.closed[id]
            let isBackHome = era.kind == .trip && lastAtHome.map { $0 > lastPhoto } ?? false
            if summarisesAll || planner.mightAnnounce(
                kind: era.kind, end: era.endDate, lastPhoto: lastPhoto, closedAt: closedAt, isBackHome: isBackHome
            ) {
                eras.append(.init(
                    id: id, kind: era.kind, title: era.title, placeName: era.mainPlaceName(in: places),
                    start: era.startDate, end: era.endDate, lastPhoto: lastPhoto,
                    // Counted when a sync saved its songs, so no playlist is
                    // built here; only eras never counted build theirs.
                    songCount: era.songCount ?? era.songs.count,
                    closedAt: closedAt, isBackHome: isBackHome
                ))
            }

            for moment in moments where everyEra || memoryDays.contains(MonthDay(moment.date, calendar: planner.calendar)) {
                guard !moment.songsAreLoose, let song = moment.songs?.first else { continue }
                memories.append(.init(
                    eraID: id, date: moment.date, placeName: Self.placeName(of: moment, in: places),
                    songTitle: song.title, artist: song.artist, openCount: openCounts[id] ?? 0
                ))
            }
        }
        usualHour = planner.usualHour(of: photoDates)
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
