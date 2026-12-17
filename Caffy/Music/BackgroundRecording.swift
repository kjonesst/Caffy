import BackgroundTasks
import MediaPlayer
import os

/// Records new plays now and then while Caffy is closed.
///
/// Caffy works out when songs were played by comparing reads of the music
/// library, so the longer it's closed, the vaguer it gets, and plays it can
/// only place within `EraBuildConfig.maxEstimatedPlayWindow` can't be matched
/// to a moment at all. iOS decides when, and whether, this really runs, from
/// how the user uses Caffy, so nothing may depend on it: plays are still
/// recorded whenever Caffy opens.
///
/// It only records. Eras are updated the next time Caffy opens, so a
/// background run stays short, and never needs the photos or the network.
enum BackgroundRecording {
    /// Also listed in Caffy-Info.plist, or iOS refuses it.
    nonisolated static let taskID = "com.kjonesst.caffy.record-listening"
    /// The least time between runs. iOS usually leaves it longer.
    private static let interval: TimeInterval = 4 * 60 * 60

    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "recording")

    /// Asks iOS to run this later. Asking again replaces the earlier request.
    static func schedule(now: Date = .now) async {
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

    /// One run: records new plays, and asks for the next run.
    static func run(in database: AppDatabase) async {
        await schedule()
        let summary = await database.recorder()?.record(now: .now)
        logger.info("Recorded in the background: \(summary.map { "\($0.newPlays) new plays" } ?? "nothing could be read", privacy: .public)")
    }
}
