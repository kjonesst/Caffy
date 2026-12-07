import Foundation
import Testing
@testable import Caffy

/// `CaffyStore.moveAside` is how the app recovers from a database that won't
/// open: it must move the derived store's files and nothing else.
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
}
