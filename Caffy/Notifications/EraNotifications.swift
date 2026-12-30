import Foundation
import os
import SwiftData
import UserNotifications

/// Caffy's notifications, as the app uses them: `NotificationScheduler` does
/// the scheduling, from what `NotificationPlanner` decides.
///
/// Caffy plans after the first sync, when the user comes back, as they leave,
/// when their subscription changes, and now and then in the background (see
/// `BackgroundRecording`). Onboarding asks for permission (see
/// `NotificationsStep`). Anyone who chose "Not now" there, or never saw that
/// step, is asked once more after their first listen, when they come back to
/// Caffy.
enum EraNotifications {
    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "notifications")
    /// Set by the first listen; asking happens on the next return to Caffy.
    private static let askPendingKey = "notificationsAskPending"
    /// Set once permission has been asked for, whatever the answer.
    private static let askedKey = "notificationsAsked"
    /// What Caffy asks to do, wherever it asks.
    nonisolated static let authorizationOptions: UNAuthorizationOptions = [.alert, .sound]

    private static let scheduler = NotificationScheduler()

    // MARK: - Planning

    /// Works out the coming notifications and replaces the scheduled ones,
    /// unless nothing has changed since the last time.
    ///
    /// - Parameter sync: the library sync, which knows how fresh the eras are.
    static func replan(context: ModelContext, sync: LibrarySync?, permissions: PermissionsManager) async {
        await scheduler.replan(
            context: context, photosReadAt: sync?.lastPhotoRead, music: permissions.music, library: permissions.library,
            erasVersion: sync?.erasVersion
        )
    }

    // MARK: - Opening and listening

    /// Records that the user opened an era, so it isn't announced to them.
    static func noteOpened(_ era: Era) {
        scheduler.noteOpened(era)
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

    // MARK: - Preview (DEBUG)

    #if DEBUG
    /// Sends one of each kind of notification from the user's own eras, ten
    /// seconds apart, ignoring every rule. Leaves the ledger and the real plan
    /// alone.
    static func preview(context: ModelContext) async {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: authorizationOptions)
        }
        let planner = NotificationPlanner(calendar: .current, now: .now)
        let places = await PlaceNames.load()
        let inputs = await NotificationInputs.read(
            from: context.container, planner: planner, places: places, openCounts: EraVisits.counts(), everyMemory: true
        )
        var samples: [NotificationPlanner.Planned] = []
        if let newest = inputs.eras.filter({ $0.songCount > 0 }).max(by: { $0.lastPhoto < $1.lastPhoto }) {
            samples.append(.init(
                key: "firstPlaylist", kind: .firstPlaylist, eraID: newest.id, date: .now,
                title: NotificationCopy.firstPlaylistTitle,
                body: NotificationCopy.firstPlaylistBody(title: newest.title, songs: newest.songCount)
            ))
        }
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
            let content = NotificationScheduler.request(for: sample, id: "", calendar: .current).content
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(index + 1) * 10, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: NotificationScheduler.previewPrefix + sample.key, content: content, trigger: trigger))
        }
        logger.info("Previewing \(samples.count) notifications")
    }
    #endif

    nonisolated static func isPreview(_ identifier: String) -> Bool {
        identifier.hasPrefix(NotificationScheduler.previewPrefix)
    }
}
