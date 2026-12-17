import Foundation
import Testing
@testable import Caffy

/// `PlaceNames` names eras' and photos' places from the cached lookups.
struct PlaceNamesTests {
    private static let hobart = Coordinate(latitude: -42.88, longitude: 147.33)
    private static let lisbon = Coordinate(latitude: 38.72, longitude: -9.14)

    private static let places = PlaceNames(entries: [
        PlaceNameCache.key(for: hobart): .init(name: PlaceName(locality: "Hobart", country: "Australia")),
        PlaceNameCache.key(for: lisbon): .init(name: PlaceName(locality: "Lisbon", country: "Portugal")),
        // Looked up, nothing there.
        "0.00,0.00": .init(name: nil)
    ])

    @Test func aClusterCentreIsFoundExactly() {
        #expect(Self.places.name(at: Self.hobart)?.locality == "Hobart")
    }

    @Test func aPhotoNearACentreTakesItsName() {
        // About 5 km from Hobart's centre.
        let photo = Coordinate(latitude: -42.84, longitude: 147.31)

        #expect(Self.places.name(at: photo)?.locality == "Hobart")
    }

    @Test func aPhotoFarFromEveryCentreHasNoName() {
        // Launceston, about 160 km away.
        let photo = Coordinate(latitude: -41.44, longitude: 147.14)

        #expect(Self.places.name(at: photo) == nil)
        #expect(Self.places.name(at: Coordinate(latitude: 0, longitude: 0)) == nil)
    }

    @Test func keysTurnBackIntoCoordinates() throws {
        let key = PlaceNameCache.key(for: Self.lisbon)
        let coordinate = try #require(PlaceNameCache.coordinate(fromKey: key))

        #expect(PlaceNameCache.key(for: coordinate) == key)
        #expect(PlaceNameCache.coordinate(fromKey: "nonsense") == nil)
    }

    @MainActor @Test func anErasCentreNamesIt() {
        let era = Era(title: "Spring at home", whenLabel: "2026", summary: "", startDate: .now, palette: .rust)
        era.centreLatitude = Self.lisbon.latitude
        era.centreLongitude = Self.lisbon.longitude

        #expect(era.mainPlaceName(in: Self.places) == "Lisbon")
        #expect(era.mainPlaceName(in: .empty) == nil)
        #expect(EraPublisher.description(for: era, places: Self.places).contains("in Lisbon,"))
    }
}
