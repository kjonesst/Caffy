import Foundation
import Observation
import os
import SwiftData

/// Keeps a copy of the listening history in the user's iCloud Drive, and
/// brings it back on a new install.
///
/// The history can't be rebuilt (Apple keeps only each song's last play), so
/// losing it with the app would lose something for good. Each install writes
/// its own file, about once a day as the user leaves Caffy, in Caffy's iCloud
/// container (not a folder the user sees in Files). A new install looks for
/// another install's file and offers to restore it.
///
/// Restoring adds plays; it never removes any. iCloud Drive holds a copy,
/// not a shared history: two iPhones never record into one history (see
/// `ListeningHistoryStore.configuration`).
@MainActor @Observable
final class HistoryBackupStore {
    enum Status: Equatable {
        /// Not looked yet.
        case unknown
        /// iCloud Drive is off, or the user isn't signed in to iCloud.
        case iCloudOff
        case notYet
        case backedUp(at: Date, plays: Int)
        case failed
    }

    /// Another install's backup that could be restored.
    struct Offer: Equatable {
        let installID: String
        let createdAt: Date
        let observedPlays: Int
        let span: DateInterval?
    }

    nonisolated static let containerID = "iCloud.com.kjonesst.caffy"
    /// Backed up at most this often, unless asked.
    nonisolated static let interval: TimeInterval = 24 * 60 * 60

    private(set) var status: Status = .unknown
    private(set) var offer: Offer?
    private(set) var isWorking = false
    /// Goes up after each restore that added plays, so the eras can be synced.
    private(set) var restores = 0

    /// Whether the user said "Not now" to the restore offer on Home.
    var offerDismissed: Bool {
        didSet { defaults.set(offerDismissed, forKey: Keys.offerDismissed) }
    }

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let defaults: UserDefaults
    /// The backup found for `offer`, kept for restoring it.
    @ObservationIgnored private var offered: HistoryBackup?

    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "backup")

    private enum Keys {
        static let installID = "historyBackupInstallID"
        static let lastBackup = "historyBackupAt"
        static let lastBackupPlays = "historyBackupPlays"
        static let offerDismissed = "historyRestoreDismissed"
    }

    init(container: ModelContainer, defaults: UserDefaults = .standard) {
        self.container = container
        self.defaults = defaults
        offerDismissed = defaults.bool(forKey: Keys.offerDismissed)
        if let at = defaults.object(forKey: Keys.lastBackup) as? Date {
            status = .backedUp(at: at, plays: defaults.integer(forKey: Keys.lastBackupPlays))
        }
    }

    /// This install's id. Made on first use; a reinstall gets a new one, so
    /// it never writes over the backup it might restore.
    var installID: String {
        if let id = defaults.string(forKey: Keys.installID) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: Keys.installID)
        return id
    }

    // MARK: - Backing up

    /// Backs up if the last backup is a day old, or `force`.
    func backUpIfDue(force: Bool = false, now: Date = .now) async {
        if !force, let at = defaults.object(forKey: Keys.lastBackup) as? Date,
           now.timeIntervalSince(at) < Self.interval, now >= at {
            return
        }
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }

        guard let folder = await Self.backupFolder() else {
            status = .iCloudOff
            return
        }
        do {
            let backup = try await Self.makeBackup(container: container, installID: installID, now: now)
            try await Self.write(backup, to: folder.appending(path: Self.fileName(for: backup.installID)))
            defaults.set(now, forKey: Keys.lastBackup)
            defaults.set(backup.observedPlays, forKey: Keys.lastBackupPlays)
            status = .backedUp(at: now, plays: backup.observedPlays)
            Self.logger.info("Backed up \(backup.plays.count) plays")
        } catch {
            status = .failed
            Self.logger.error("Backing up failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Restoring

    /// Looks in iCloud Drive for another install's backup with plays this
    /// one doesn't have, and offers the one with the most.
    func lookForOffer() async {
        guard let folder = await Self.backupFolder() else {
            if status == .unknown { status = .iCloudOff }
            return
        }
        if status == .unknown { status = .notYet }
        let others = await Self.readBackups(in: folder, excluding: installID)
        guard let best = others.max(by: { ($0.observedPlays, $0.createdAt) < ($1.observedPlays, $1.createdAt) }),
              best.observedPlays > 0,
              let existing = try? await Self.existingPlays(container: container),
              !HistoryBackup.merge(existing: existing, incoming: best.plays).isEmpty
        else {
            offer = nil
            offered = nil
            return
        }
        offered = best
        offer = Offer(
            installID: best.installID, createdAt: best.createdAt,
            observedPlays: best.observedPlays, span: best.observedSpan
        )
    }

    /// Adds the offered backup's plays to the history. Returns how many were
    /// added, or `nil` if it failed.
    @discardableResult
    func restore() async -> Int? {
        guard let backup = offered, !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            let added = try await Self.apply(backup, container: container, defaults: defaults)
            offer = nil
            offered = nil
            offerDismissed = true
            if added > 0 { restores += 1 }
            Self.logger.info("Restored \(added) plays")
            return added
        } catch {
            Self.logger.error("Restoring failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    // MARK: - Files

    nonisolated static func fileName(for installID: String) -> String {
        "history-\(installID).json"
    }

    /// Caffy's backup folder in iCloud Drive, made if needed. `nil` when
    /// iCloud Drive isn't available. Asking can take a while the first
    /// time, so it's never asked on the main thread.
    @concurrent
    private nonisolated static func backupFolder() async -> URL? {
        guard let root = FileManager.default.url(forUbiquityContainerIdentifier: containerID) else { return nil }
        let folder = root.appending(path: "Backups", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @concurrent
    private nonisolated static func makeBackup(container: ModelContainer, installID: String, now: Date) async throws -> HistoryBackup {
        let context = ModelContext(container)
        let plays = try context.fetch(FetchDescriptor<RecordedPlay>(sortBy: [SortDescriptor(\.start)]))
        var first = FetchDescriptor<LibrarySongState>(sortBy: [SortDescriptor(\.firstSeenAt)])
        first.fetchLimit = 1
        let firstSeen = try context.fetch(first).first?.firstSeenAt
        let firstRecorded = plays.filter { !$0.isSeeded }.map(\.recordedAt).min()
        return HistoryBackup(
            installID: installID, createdAt: now,
            recordingSince: [firstSeen, firstRecorded].compactMap { $0 }.min(),
            plays: plays.map(HistoryBackup.Play.init)
        )
    }

    @concurrent
    private nonisolated static func existingPlays(container: ModelContainer) async throws -> [HistoryBackup.Play] {
        try ModelContext(container).fetch(FetchDescriptor<RecordedPlay>()).map(HistoryBackup.Play.init)
    }

    @concurrent
    private nonisolated static func write(_ backup: HistoryBackup, to url: URL) async throws {
        let data = try JSONEncoder().encode(backup)
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { url in
            do { try data.write(to: url, options: .atomic) } catch { writeError = error }
        }
        if let error = coordinationError ?? writeError { throw error }
    }

    /// Every other install's backup in `folder`. Files still in iCloud are
    /// downloaded as they're read.
    @concurrent
    private nonisolated static func readBackups(in folder: URL, excluding installID: String) async -> [HistoryBackup] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        // A file not downloaded yet is listed as ".name.icloud".
        let files = Set(names.map { name in
            name.hasPrefix(".") && name.hasSuffix(".icloud") ? String(name.dropFirst().dropLast(7)) : name
        })
        return files
            .filter { $0.hasPrefix("history-") && $0.hasSuffix(".json") && $0 != fileName(for: installID) }
            .compactMap { name in
                let url = folder.appending(path: name)
                var data: Data?
                var error: NSError?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { url in
                    data = try? Data(contentsOf: url)
                }
                guard let data, let backup = try? JSONDecoder().decode(HistoryBackup.self, from: data),
                      backup.version <= HistoryBackup.currentVersion
                else { return nil }
                return backup
            }
    }

    /// Adds `backup`'s new plays, and marks seeded plays it saw happen as
    /// observed. Returns how many plays were added.
    @concurrent
    private nonisolated static func apply(_ backup: HistoryBackup, container: ModelContainer, defaults: UserDefaults) async throws -> Int {
        let context = ModelContext(container)
        let existing = try context.fetch(FetchDescriptor<RecordedPlay>())
        let merge = HistoryBackup.merge(existing: existing.map(HistoryBackup.Play.init), incoming: backup.plays)
        guard !merge.isEmpty else { return 0 }
        for play in existing where merge.unseed.contains(HistoryBackup.Play(play).key) {
            play.isSeeded = false
        }
        for play in merge.insert {
            context.insert(play.recorded)
        }
        // The one-off fix that marks plays from before recording began as
        // seeded must never run on restored plays, which are older than this
        // install's recording but were seen happening.
        defaults.set(true, forKey: ListeningHistoryStore.markSeededPlaysKey)
        try context.save()
        return merge.insert.count
    }
}
