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
    }
}
