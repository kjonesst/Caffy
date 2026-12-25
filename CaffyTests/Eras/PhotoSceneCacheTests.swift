import Foundation
import Testing
@testable import Caffy

/// What photos show is remembered between launches, and forgotten when it no
/// longer holds.
struct PhotoSceneCacheTests {
    private static let taken = Date(timeIntervalSinceReferenceDate: 800_000_000.123_456)

    /// Saves one beach photo and one with no scenes, as a launch of the app would.
    private func savedFile(rules: String = "v1") async -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: "PhotoScenes-\(UUID().uuidString).json")
        let cache = PhotoSceneCache(fileURL: file, rules: rules)
        await cache.store([.beach, .hike], for: "a", modified: Self.taken)
        await cache.store([], for: "b", modified: nil)
        await cache.save()
        return file
    }

    @Test func resultsSurviveBetweenLaunches() async {
        let file = await savedFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let next = PhotoSceneCache(fileURL: file, rules: "v1")

        #expect(await next.scenes(for: "a", modified: Self.taken) == [.beach, .hike])
        // Showing nothing special is an answer too, so it isn't asked again.
        #expect(await next.scenes(for: "b", modified: nil) == [])
        #expect(await next.scenes(for: "c", modified: nil) == nil)
    }

    @Test func anEditedPhotoIsLookedAtAgain() async {
        let file = await savedFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let next = PhotoSceneCache(fileURL: file, rules: "v1")

        #expect(await next.scenes(for: "a", modified: Self.taken.addingTimeInterval(60)) == nil)
    }

    @Test func newRulesStartAgain() async {
        let file = await savedFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let next = PhotoSceneCache(fileURL: file, rules: "v2")

        #expect(await next.scenes(for: "a", modified: Self.taken) == nil)
    }

    @Test func aDeletedPhotoIsForgottenInTheFileToo() async throws {
        let file = await savedFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let next = PhotoSceneCache(fileURL: file, rules: "v1") { _ in ["b"] }

        #expect(await next.scenes(for: "a", modified: Self.taken) == nil)
        #expect(await next.scenes(for: "b", modified: nil) == [])
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("beach"))
    }

    /// Caches are never backed up, so what photos show doesn't leave the iPhone.
    @Test func theFileIsNeverBackedUp() {
        #expect(PhotoSceneCache.standardFileURL.path.hasPrefix(URL.cachesDirectory.path))
    }

    @Test func photosAreReadAFewAtATimeAndUnreadableOnesLeftOut() async {
        let counter = InFlight()
        let ids = (0..<20).map(String.init)
        let found = await PhotoReads.read(ids, atMost: 3) { id -> Int? in
            await counter.start()
            try? await Task.sleep(for: .milliseconds(2))
            await counter.stop()
            return id == "7" ? nil : Int(id)
        }

        #expect(found.count == 19 && found["7"] == nil && found["12"] == 12)
        let most = await counter.most
        #expect(most > 1 && most <= 3)
        #expect(await PhotoReads.read([], atMost: 3) { _ in 1 }.isEmpty)
    }

    private actor InFlight {
        private var now = 0
        private(set) var most = 0
        func start() { now += 1; most = max(most, now) }
        func stop() { now -= 1 }
    }
}
