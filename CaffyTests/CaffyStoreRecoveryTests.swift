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
