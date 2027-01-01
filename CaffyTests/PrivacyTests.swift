import Foundation
import Testing
@testable import Caffy

/// Small privacy guarantees that are easy to undo by accident.
struct PrivacyTests {
    /// Coordinates sent to Apple Maps are rounded to about 1 km, the same
    /// precision the place-name cache uses, so an exact address never leaves
    /// the device.
    @Test func geocodingSendsRoundedCoordinates() {
        let home = Coordinate(latitude: -33.868_812, longitude: 151.209_296)
        let rounded = MapKitPlaceLookup.rounded(home)

        #expect(rounded == Coordinate(latitude: -33.87, longitude: 151.21))
        #expect(PlaceNameCache.key(for: rounded) == PlaceNameCache.key(for: home))
    }

    /// Recording with the iPhone locked needs the listening history to be
    /// readable then. The eras, which hold places, must not be.
    @Test(.enabled(if: isOnDevice, "The simulator doesn't protect files"))
    func onlyTheListeningHistoryOpensWhileLocked() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try CaffyStore.openForApp(folder: folder).get()
        func protection(_ name: String) throws -> FileProtectionType? {
            try FileManager.default.attributesOfItem(atPath: folder.appending(path: name).path)[.protectionKey] as? FileProtectionType
        }
        for suffix in ["", "-wal", "-shm"] {
            #expect(try protection("ListeningHistory.store" + suffix) == .completeUntilFirstUserAuthentication)
        }
        #expect(try protection("default.store") == .completeUnlessOpen)
        withExtendedLifetime(container) {}
    }

    #if targetEnvironment(simulator)
    private static let isOnDevice = false
    #else
    private static let isOnDevice = true
    #endif

    /// iOS refuses background recording unless the app says it does it.
    @Test func backgroundRecordingIsDeclared() {
        let info = Bundle.main.infoDictionary
        #expect(info?["BGTaskSchedulerPermittedIdentifiers"] as? [String] == [BackgroundRecording.taskID])
        #expect(info?["UIBackgroundModes"] as? [String] == ["fetch"])
        // What Xcode generates is still there too.
        #expect(info?["NSPhotoLibraryUsageDescription"] != nil)
        #expect(info?["UILaunchScreen"] != nil)
    }

    /// The App Store needs a privacy manifest, and it must be in the app.
    @Test func thePrivacyManifestShipsInTheApp() throws {
        // The tests run inside the app, so `Bundle.main` is Caffy.app.
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let manifest = try #require(
            try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        )
        #expect(manifest["NSPrivacyTracking"] as? Bool == false)
        let apis = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(apis.contains { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults" })
        // `SyncRecord.currentBuild` reads the dates of the app's files.
        #expect(apis.contains { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryFileTimestamp" })
    }
}
