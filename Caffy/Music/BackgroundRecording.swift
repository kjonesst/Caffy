import BackgroundTasks
import MediaPlayer
import os
import SwiftData

/// Records new plays now and then while Caffy is closed, then brings the eras
/// up to date and plans notifications, so a trip taken without opening Caffy
/// is still announced.
///
/// Caffy works out when songs were played by comparing reads of the music
/// library, so the longer it's closed, the vaguer it gets, and plays it can
/// only place within `EraBuildConfig.maxEstimatedPlayWindow` can't be matched
/// to a moment at all. iOS decides when, and whether, this really runs, from
/// how the user uses Caffy, so nothing may depend on it: plays are still
/// recorded whenever Caffy opens.
///
/// Recording comes first, since it's quick and works while the iPhone is
/// locked. The eras can't be opened then, unless Caffy already had them open,
/// so the rest waits for a run that finds it unlocked. A run lasts about 30
/// seconds: a sync that needs longer carries on when Caffy next runs.
enum BackgroundRecording {
    /// Also listed in Caffy-Info.plist, or iOS refuses it.
    nonisolated static let taskID = "com.kjonesst.caffy.record-listening"
    /// The least time between runs. iOS usually leaves it longer.
    private static let interval: TimeInterval = 4 * 60 * 60
    /// The same, after a run that found the iPhone locked.
    private static let intervalAfterLocked: TimeInterval = 60 * 60

    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "recording")

    /// Asks iOS to run this later. Asking again replaces the earlier request.
    static func schedule(now: Date = .now) async {
        await schedule(after: interval, now: now)
    }

    private static func schedule(after interval: TimeInterval, now: Date = .now) async {
        // Without access there's nothing to record. Never prompts.
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = now.addingTimeInterval(interval)
        do {
            try await BGTaskScheduler.shared.submitTaskRequest(request)
        } catch {
            // Background App Refresh is off, or this is the simulator.
            logger.info("Background recording wasn't scheduled: \(String(describing: error), privacy: .public)")
        }
    }

    /// One run: asks for the next one, records new plays, then updates the
    /// eras and notifications.
    static func run(in database: AppDatabase, permissions: PermissionsManager) async {
        await schedule()
        let summary = await database.recorder()?.record(now: .now)
        logger.info("Recorded in the background: \(summary.map { "\($0.newPlays) new plays" } ?? "nothing could be read", privacy: .public)")

        // Unlocked since Caffy was launched in the background, perhaps.
        database.openIfLocked()
        guard case .open(let container) = database.state else {
            await schedule(after: intervalAfterLocked)
            return
        }
        let work = Task { await update(database.librarySync(), in: container, permissions: permissions) }
        await finish(work)
    }

    /// Reads new photos, updates the eras, and plans notifications from them.
    static func update(_ sync: LibrarySync?, in container: ModelContainer, permissions: PermissionsManager) async {
        await permissions.refresh()
        // Without Apple Music every era is locked, so there's only what was
        // scheduled before to cancel.
        if !permissions.isMusicLocked {
            let outcome = await sync?.sync()
            logger.info("Synced in the background: \(String(describing: outcome), privacy: .public)")
        }
        await EraNotifications.replan(context: container.mainContext, sync: sync, permissions: permissions)
        // A new trip's notification names its place once that's been looked up.
        if let sync, sync.isNamingEras {
            await sync.erasNamed()
            await EraNotifications.replan(context: container.mainContext, sync: sync, permissions: permissions)
        }
    }

    /// Waits for `work`, or until iOS says the time is up, which it does by
    /// cancelling this task. `work` itself isn't cancelled: a sync stopped
    /// halfway could save eras without their colours, while one that's only
    /// suspended carries on.
    static func finish(_ work: Task<Void, Never>) async {
        let (finished, continuation) = AsyncStream.makeStream(of: Void.self)
        Task {
            await work.value
            continuation.finish()
        }
        // Ends when the stream does, or when this task is cancelled.
        for await _ in finished {}
    }
}
