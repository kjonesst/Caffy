import CoreLocation
import Foundation
import MapKit
import Network

/// Names places with Apple's reverse geocoding (`MKReverseGeocodingRequest`).
///
/// This sends the coordinate to Apple, never to a Caffy server. The pipeline
/// only asks about home, trip destinations and where the photos on each era's
/// card were taken (up to five, and usually fewer places), and
/// `CachedPlaceNamer` makes sure each is asked about once.
///
/// Apple limits how often an app may geocode, so lookups are spaced at least
/// `minimumInterval` apart. A rate-limited or offline lookup reports
/// `.failed`, so it isn't cached and the next sync tries again. A place Apple
/// says it can't name reports `.notFound`, so it's asked about only once.
nonisolated struct MapKitPlaceLookup: PlaceLookup {
    var minimumInterval: Duration = .seconds(1)

    /// Shared by every lookup in the app, so the spacing holds across syncs.
    private static let throttle = RequestThrottle()

    func lookUp(_ coordinate: Coordinate) async -> PlaceLookupResult {
        await Self.throttle.wait(minimumInterval)
        let rounded = Self.rounded(coordinate)
        return await Self.lookUpOnMain(latitude: rounded.latitude, longitude: rounded.longitude)
    }

    /// The coordinate sent to Apple, rounded to 2 decimal places (about
    /// 1 km), the same precision `PlaceNameCache` keys its names by. That's
    /// plenty to name a town, and it doesn't reveal an exact address.
    nonisolated static func rounded(_ coordinate: Coordinate) -> Coordinate {
        Coordinate(
            latitude: (coordinate.latitude * 100).rounded() / 100,
            longitude: (coordinate.longitude * 100).rounded() / 100
        )
    }

    /// MapKit delivers its results on the main actor, and its objects can't
    /// leave it, so the whole lookup happens there and only the plain result
    /// comes back.
    @MainActor
    private static func lookUpOnMain(latitude: Double, longitude: Double) async -> PlaceLookupResult {
        // No request can be made for a location that isn't on the map, now or later.
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)) else {
            return .notFound
        }
        // Titles are written in English for now, so names match them.
        request.preferredLocale = Locale(identifier: "en")
        do {
            let items = try await request.mapItems
            // Out at sea MapKit succeeds with an empty city name, so a blank
            // name counts as no town at all.
            func city(_ representations: MKAddressRepresentations) -> String? {
                let name = representations.cityName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return name.isEmpty ? nil : name
            }
            guard let representations = items.lazy.compactMap(\.addressRepresentations).first(where: { city($0) != nil }),
                  let name = city(representations)
            else { return .notFound }
            return .found(PlaceName(locality: name, country: representations.regionName))
        } catch {
            guard isNowhere(error) else { return .failed }
            return result(for: error, isOnline: await isOnline())
        }
    }

    /// What a failed lookup says about the place. "No such place" is only
    /// believed online: it's remembered for good, so taking it from a phone
    /// with no connection could cost a real town its name.
    nonisolated static func result(for error: any Error, isOnline: Bool) -> PlaceLookupResult {
        isNowhere(error) && isOnline ? .notFound : .failed
    }

    /// Apple has nothing at the location (seen at the South Pole). Being
    /// rate-limited or unable to reach the server are other errors.
    private nonisolated static func isNowhere(_ error: any Error) -> Bool {
        (error as? MKError)?.code == .placemarkNotFound
    }

    private nonisolated static func isOnline() async -> Bool {
        // The monitor's first answer is the connection as it is now.
        for await path in NWPathMonitor() { return path.status == .satisfied }
        return false
    }

    /// The cache-backed namer the app uses.
    static func cachedNamer(cacheFile: URL? = PlaceNameCache.standardFileURL) -> CachedPlaceNamer<MapKitPlaceLookup> {
        CachedPlaceNamer(lookup: MapKitPlaceLookup(), cache: PlaceNameCache(fileURL: cacheFile))
    }
}

/// Spaces calls out so they happen at most once per interval, in the order
/// they arrive.
private actor RequestThrottle {
    private var next: ContinuousClock.Instant?

    func wait(_ interval: Duration) async {
        let clock = ContinuousClock()
        let slot = max(clock.now, next ?? clock.now)
        // Claim the slot before sleeping, so a call arriving meanwhile queues
        // after this one instead of sharing its slot.
        next = slot + interval
        try? await clock.sleep(until: slot)
    }
}
