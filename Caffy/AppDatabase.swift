import Foundation
import Observation
import SwiftData

/// Caffy's database as the app holds it, opened once when it launches.
///
/// iOS can launch Caffy in the background to record plays (see
/// `BackgroundRecording`) while the iPhone is locked. The eras, which say
/// where the user has been, can't be opened then, so this waits until Caffy is
/// on screen. The listening history can be, which is all recording needs.
@MainActor @Observable
final class AppDatabase {
    enum State {
        case open(ModelContainer)
        /// The iPhone is locked. Nothing is wrong; `openIfLocked()` tries again.
        case locked
        case failed(Error)
    }

    private(set) var state: State

    @ObservationIgnored private let folder: URL?
    @ObservationIgnored private let reader: any MusicLibraryReader
    @ObservationIgnored private var sharedRecorder: ListeningRecorder?
    @ObservationIgnored private var sharedSync: LibrarySync?

    /// - Parameter folder: where the stores go, for tests. `nil` is the app's
    ///   own place.
    init(folder: URL? = nil, reader: any MusicLibraryReader = MediaPlayerLibraryReader()) {
        self.folder = folder
        self.reader = reader
        state = Self.open(folder: folder)
    }

    /// Opens the database if the iPhone was locked the last time.
    func openIfLocked() {
        guard case .locked = state else { return }
        state = Self.open(folder: folder)
    }

    private static func open(folder: URL?) -> State {
        switch CaffyStore.openForApp(folder: folder) {
        case .success(let container): .open(container)
        case .failure(is CaffyStore.Locked): .locked
        case .failure(let error): .failed(error)
        }
    }

    /// The one recorder everything shares, so a pass in the background and one
    /// on returning to the app can't both count the same plays. `nil` when
    /// the listening history can't be opened.
    ///
    /// If the first pass is made while locked, the recorder keeps the
    /// container it opened then, with only the history in it, even once the
    /// rest is open: both read and write the same file.
    func recorder() -> ListeningRecorder? {
        if let sharedRecorder { return sharedRecorder }
        let container: ModelContainer? = switch state {
        case .open(let container): container
        case .locked: try? CaffyStore.openHistoryOnly(folder: folder)
        case .failed: nil
        }
        sharedRecorder = container.map { ListeningRecorder(modelContainer: $0, reader: reader) }
        return sharedRecorder
    }

    /// The one library sync everything shares. Onboarding's last step starts
    /// it, and the main app carries on with it, so the first sync isn't made
    /// twice. `nil` until the database is open.
    func librarySync() -> LibrarySync? {
        if let sharedSync { return sharedSync }
        guard case .open(let container) = state else { return nil }
        sharedSync = LibrarySync.live(context: container.mainContext, recorder: recorder())
        return sharedSync
    }
}
