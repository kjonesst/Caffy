import Foundation
import os
import SwiftData
import UserNotifications

/// Schedules Caffy's notifications with iOS, from what `NotificationPlanner`
/// decides, and keeps the `NotificationLedger` on the device.
///
/// Caffy plans after each sync, when the user comes back, and as they leave,
/// so an era they've just opened is never announced. Onboarding asks for
/// permission (see `NotificationsStep`). Anyone who chose "Not now" there, or
/// never saw that step, is asked once more after their first listen, when
/// they come back to Caffy.
enum EraNotifications {
    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "notifications")
    private static let ledgerKey = "notificationLedger"
    /// Set by the first listen; asking happens on the next return to Caffy.
    private static let askPendingKey = "notificationsAskPending"
    /// Set once permission has been asked for, whatever the answer.
    private static let askedKey = "notificationsAsked"
    /// Every request Caffy schedules starts with this.
    private static let idPrefix = "caffy."
    /// What Caffy asks to do, wherever it asks.
    nonisolated static let authorizationOptions: UNAuthorizationOptions = [.alert, .sound]
    nonisolated private static let previewPrefix = "caffy.preview."

    /// The plan in progress, so two plans never interleave.
    private static var planning: Task<Void, Never>?

    // MARK: - Planning

    /// Works out the coming notifications and replaces the scheduled ones.
    static func replan(context: ModelContext, now: Date = .now) async {
        let previous = planning
        let task = Task {
            await previous?.value
            await planNow(context: context, now: now)
        }
        planning = task
        await task.value
    }

    private static func planNow(context: ModelContext, now: Date) async {
        let center = UNUserNotificationCenter.current()
        var ledger = loadLedger(now: now)
        ledger.settle(now: now)

        let planner = NotificationPlanner(calendar: .current, now: now)
        var planned: [NotificationPlanner.Planned] = []
        if await isAllowed(center) {
            let inputs = Inputs(context: context, planner: planner, places: await PlaceNames.load())
            planned = planner.plan(
                eras: inputs.eras, memories: inputs.memories, usualHour: inputs.usualHour, ledger: ledger
            )
        }

        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(idPrefix) && !$0.hasPrefix(previewPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        for notification in planned {
            do {
                try await center.add(request(for: notification, id: idPrefix + notification.key))
            } catch {
                logger.error("Scheduling \(notification.key, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                continue
            }
            ledger.scheduled.append(.init(key: notification.key, date: notification.date))
        }
        saveLedger(ledger)
        logger.info("Planned \(planned.count) notifications")
    }

    private static func isAllowed(_ center: UNUserNotificationCenter) async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    private static func request(for notification: NotificationPlanner.Planned, id: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.threadIdentifier = notification.kind.rawValue
        content.userInfo = [NotificationRouter.eraIDKey: notification.eraID]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: notification.date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }

    // MARK: - Opening and listening

    /// Records that the user opened an era, so it isn't announced to them.
    static func noteOpened(_ era: Era, now: Date = .now) {
        guard !era.isSample, let id = era.eraID else { return }
        var ledger = loadLedger(now: now)
        ledger.opened[id] = now
        saveLedger(ledger)
    }

    /// Called after a listen worked. The first one sets up asking for
    /// permission when the user comes back from Apple Music.
    static func listened() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: askedKey) else { return }
        defaults.set(true, forKey: askPendingKey)
    }

    /// Asks for permission if a listen has set it up and iOS hasn't asked
    /// yet. Returns whether notifications were just allowed.
    static func askIfDue() async -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: askPendingKey), !defaults.bool(forKey: askedKey) else { return false }
        defaults.set(true, forKey: askedKey)
        defaults.set(false, forKey: askPendingKey)
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return false }
        do {
            return try await center.requestAuthorization(options: authorizationOptions)
        } catch {
            logger.error("Asking for notifications failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    // MARK: - Ledger

    private static func loadLedger(now: Date) -> NotificationLedger {
        if let data = UserDefaults.standard.data(forKey: ledgerKey),
           let ledger = try? JSONDecoder().decode(NotificationLedger.self, from: data) {
            return ledger
        }
        return NotificationLedger(firstUsed: now)
    }

    private static func saveLedger(_ ledger: NotificationLedger) {
        guard let data = try? JSONEncoder().encode(ledger) else { return }
        UserDefaults.standard.set(data, forKey: ledgerKey)
    }

    // MARK: - Preview (DEBUG)

    #if DEBUG
    /// Sends one of each kind of notification from the user's own eras, 10,
    /// 20 and 30 seconds from now, ignoring every rule. They show even with
    /// Caffy open. Leaves the ledger and the real plan alone.
    static func preview(context: ModelContext) async {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: authorizationOptions)
        }
        let planner = NotificationPlanner(calendar: .current, now: .now)
        let inputs = Inputs(context: context, planner: planner, places: await PlaceNames.load(), everyEra: true)
        var samples: [NotificationPlanner.Planned] = []
        if let trip = inputs.eras.filter({ $0.kind == .trip && $0.songCount > 0 }).max(by: { $0.lastPhoto < $1.lastPhoto }) {
            let days = Calendar.current.dateComponents([.day], from: trip.start, to: trip.lastPhoto).day.map { $0 + 1 } ?? 1
            samples.append(.init(
                key: "newTrip", kind: .newTrip, eraID: trip.id, date: .now,
                title: NotificationCopy.newTripTitle(title: trip.title, place: trip.placeName),
                body: NotificationCopy.newTripBody(songs: trip.songCount, days: days)
            ))
        }
        if let closed = inputs.eras.filter({ $0.kind == .home && $0.end != nil && $0.songCount > 0 }).max(by: { $0.lastPhoto < $1.lastPhoto }) {
            samples.append(.init(
                key: "eraClosed", kind: .eraClosed, eraID: closed.id, date: .now,
                title: closed.title, body: NotificationCopy.eraClosedBody(songs: closed.songCount)
            ))
        }
        if let memory = inputs.memories.randomElement() {
            let years = max(1, Calendar.current.dateComponents([.year], from: memory.date, to: .now).year ?? 1)
            samples.append(.init(
                key: "onThisDay", kind: .onThisDay, eraID: memory.eraID, date: .now,
                title: NotificationCopy.onThisDayTitle(years: years),
                body: NotificationCopy.onThisDayBody(place: memory.placeName, song: memory.songTitle, artist: memory.artist)
            ))
        }
        for (index, sample) in samples.enumerated() {
            let content = request(for: sample, id: "").content
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(index + 1) * 10, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: previewPrefix + sample.key, content: content, trigger: trigger))
        }
        logger.info("Previewing \(samples.count) notifications")
    }
    #endif

    nonisolated static func isPreview(_ identifier: String) -> Bool {
        identifier.hasPrefix(previewPrefix)
    }
}

/// What the planner needs, read from the saved eras.
private struct Inputs {
    var eras: [NotificationPlanner.EraSummary] = []
    var memories: [NotificationPlanner.Memory] = []
    var usualHour = NotificationPlanner.defaultHour

    /// - Parameter everyEra: summarise every era, not only those recent
    ///   enough to announce. Counting songs is the slow part.
    /// - Parameter places: names for the eras' and photos' places.
    init(context: ModelContext, planner: NotificationPlanner, places: PlaceNames, everyEra: Bool = false) {
        let all = (try? context.fetch(FetchDescriptor<Era>())) ?? []
        let memoryDays = planner.memoryDays
        let openCounts = EraVisits.counts()
        var photoDates: [Date] = []

        for era in all where era.isLive && !era.isSample {
            guard let id = era.eraID else { continue }
            let moments = era.moments.filter(\.isLive)
            photoDates += moments.map(\.date)

            let newest = moments.max { $0.date < $1.date }
            let lastPhoto = newest.map { $0.endDate ?? $0.date } ?? era.startDate
            if everyEra || planner.mightAnnounce(kind: era.kind, end: era.endDate, lastPhoto: lastPhoto) {
                eras.append(.init(
                    id: id, kind: era.kind, title: era.title, placeName: era.mainPlaceName(in: places),
                    start: era.startDate, end: era.endDate, lastPhoto: lastPhoto,
                    // Counted when a sync saved its songs, so no playlist is
                    // built here; only eras never counted build theirs.
                    songCount: era.songCount ?? era.songs.count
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
