import Foundation
import SwiftData
import Testing
@testable import Caffy

/// How the app recovers from a database that won't open: only a broken era
/// store may be moved, and listening history never.
@MainActor
struct CaffyStoreRecoveryTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func touch(_ name: String) throws {
        try Data("x".utf8).write(to: folder.appendingPathComponent(name))
    }

    private func files() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
    }

    @Test func movesTheStoreAndItsSideFilesAside() throws {
        for name in ["default.store", "default.store-wal", "default.store-shm"] { try touch(name) }

        try CaffyStore.moveAside(folder.appendingPathComponent("default.store"), now: Date(timeIntervalSince1970: 100))

        #expect(try files() == [
            "default.store.unreadable-100", "default.store.unreadable-100-wal", "default.store.unreadable-100-shm"
        ])
    }

    @Test func leavesTheListeningHistoryAlone() throws {
        for name in ["default.store", "ListeningHistory.store", "ListeningHistory.store-wal"] { try touch(name) }

        try CaffyStore.moveAside(folder.appendingPathComponent("default.store"), now: Date(timeIntervalSince1970: 100))

        #expect(try files() == ["default.store.unreadable-100", "ListeningHistory.store", "ListeningHistory.store-wal"])
    }

    @Test func aMissingStoreIsNotAnError() throws {
        try CaffyStore.moveAside(folder.appendingPathComponent("default.store"))
        #expect(try files().isEmpty)
    }

    @Test func puttingAStoreBackReplacesWhatWasMadeSince() throws {
        let store = folder.appendingPathComponent("default.store")
        for name in ["default.store", "default.store-wal"] { try touch(name) }
        let aside = try CaffyStore.moveAside(store, now: Date(timeIntervalSince1970: 100))
        for name in ["default.store", "default.store-shm"] { try Data("new".utf8).write(to: folder.appendingPathComponent(name)) }

        try CaffyStore.putBack(aside, to: store)

        #expect(try files() == ["default.store", "default.store-wal"])
        #expect(try Data(contentsOf: store) == Data("x".utf8))
    }

    @Test func onlyTheLatestCopyIsKept() throws {
        let store = folder.appendingPathComponent("default.store")
        let names = ["default.store", "ListeningHistory.store", "default.store.unreadable-100", "default.store.unreadable-100-wal",
                     "default.store.unreadable-200", "default.store.unreadable-200-wal"]
        for name in names { try touch(name) }

        CaffyStore.removeCopies(of: store, except: folder.appendingPathComponent("default.store.unreadable-200"))

        #expect(try files() == ["default.store", "ListeningHistory.store", "default.store.unreadable-200", "default.store.unreadable-200-wal"])
    }

    // MARK: - Opening

    private static let garbage = Data(repeating: 0x2A, count: 20_000)

    /// Saves one era and one library read, then closes the database.
    private func saveDatabase() throws {
        let context = ModelContext(try CaffyStore.makeContainer(folder: folder))
        context.insert(Era(title: "Sydney", whenLabel: "2026", summary: "", startDate: .now, palette: .rust))
        context.insert(ListeningCheck(at: .now, songCount: 7, newExactPlays: 0, newEstimatedPlays: 0))
        try context.save()
    }

    private func replaceWithGarbage(_ name: String) throws {
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name + suffix))
        }
        try Self.garbage.write(to: folder.appendingPathComponent(name))
    }

    @Test func aHealthyDatabaseJustOpens() throws {
        try saveDatabase()
        let context = ModelContext(try CaffyStore.openForApp(folder: folder).get())
        #expect(try context.fetchCount(FetchDescriptor<Era>()) == 1)
        #expect(try files().allSatisfy { !$0.contains("unreadable") })
    }

    @Test func aBrokenEraStoreIsReplacedAndHistoryKept() throws {
        try saveDatabase()
        try replaceWithGarbage("default.store")

        let context = ModelContext(try CaffyStore.openForApp(folder: folder).get())

        #expect(try context.fetchCount(FetchDescriptor<Era>()) == 0)
        #expect(try context.fetch(FetchDescriptor<ListeningCheck>()).map(\.songCount) == [7])
        let copy = try #require(try files().first { $0.contains("unreadable") })
        #expect(try Data(contentsOf: folder.appendingPathComponent(copy)) == Self.garbage)
    }

    // MARK: - Locked

    /// Makes the era store unreadable, as iOS does while the iPhone is locked.
    private func setErasLocked(_ locked: Bool) throws {
        for name in try files() where name.hasPrefix("default.store") {
            try FileManager.default.setAttributes(
                [.posixPermissions: locked ? 0o000 : 0o644], ofItemAtPath: folder.appendingPathComponent(name).path
            )
        }
    }

    /// Caffy can be launched in the background while the iPhone is locked.
    /// The eras it can't read then aren't broken, and mustn't be replaced.
    @Test func aLockedEraStoreIsLeftAlone() throws {
        try saveDatabase()
        let before = try files()
        try setErasLocked(true)

        for _ in 0..<3 {
            #expect(throws: CaffyStore.Locked.self) { try CaffyStore.openForApp(folder: folder).get() }
        }
        #expect(try files() == before)

        try setErasLocked(false)
        let context = ModelContext(try CaffyStore.openForApp(folder: folder).get())
        #expect(try context.fetch(FetchDescriptor<Era>()).map(\.title) == ["Sydney"])
    }

    @Test func playsAreRecordedWhileTheErasAreLocked() async throws {
        try saveDatabase()
        try setErasLocked(true)
        let played = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let music = FakeMusicLibrary([.fixture(1, catalogID: "42", lastPlayed: played, count: 1)])

        let database = AppDatabase(folder: folder, reader: music)
        guard case .locked = database.state else { Issue.record("It should be locked, not \(database.state)"); return }
        let recorder = try #require(database.recorder())
        #expect(await recorder.record(now: played.addingTimeInterval(60))?.newPlays == 1)

        // Still locked: nothing happens. Unlocked: it opens, with the plays.
        database.openIfLocked()
        guard case .locked = database.state else { Issue.record("It should still be locked"); return }
        try setErasLocked(false)
        database.openIfLocked()
        guard case .open(let container) = database.state else { Issue.record("It should be open, not \(database.state)"); return }
        let context = ModelContext(container)
        #expect(try context.fetch(FetchDescriptor<Era>()).map(\.title) == ["Sydney"])
        #expect(try context.fetch(FetchDescriptor<RecordedPlay>()).map(\.songID) == ["42"])
        // Everything goes on sharing the one recorder.
        #expect(database.recorder() === recorder)
        #expect(await recorder.record(now: played.addingTimeInterval(120))?.newPlays == 0)
    }

    @Test func aBrokenHistoryStoreHasNoRecorder() throws {
        try saveDatabase()
        try replaceWithGarbage("ListeningHistory.store")
        let database = AppDatabase(folder: folder, reader: FakeMusicLibrary([]))
        guard case .failed = database.state else { Issue.record("It should have failed, not \(database.state)"); return }
        #expect(database.recorder() == nil)
    }

    /// However often the app is opened, the healthy era store stays put.
    @Test func aBrokenHistoryStoreLeavesTheErasAlone() throws {
        try saveDatabase()
        try replaceWithGarbage("ListeningHistory.store")

        for _ in 0..<3 {
            #expect(throws: (any Error).self) { try CaffyStore.openForApp(folder: folder).get() }
        }

        #expect(try files().allSatisfy { !$0.contains("unreadable") })
        #expect(try Data(contentsOf: folder.appendingPathComponent("ListeningHistory.store")) == Self.garbage)
        let eras = ModelContext(try ModelContainer(
            for: Schema(CaffyStore.derivedModels), configurations: CaffyStore.derivedConfiguration(folder: folder)
        ))
        #expect(try eras.fetchCount(FetchDescriptor<Era>()) == 1)
    }
}
