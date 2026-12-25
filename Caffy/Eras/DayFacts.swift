import Foundation

/// What's known about an era whose photos were all taken on one day.
///
/// A lone day says little about a season, so its title comes from the day
/// itself: where it was, what the photos show, and what was playing.
nonisolated struct DayFacts: Equatable, Sendable {
    /// 1 for Sunday to 7 for Saturday. `nil` when the photos were taken so far
    /// from the iPhone's time zone that the day could be wrong.
    var weekday: Int?
    /// Such as "Christmas Day". `nil` on other days, and whenever `weekday` is.
    var occasion: String?
    /// The town or suburb the photos were taken in. `nil` when it isn't known,
    /// or not yet (see `UnnamedEra`).
    var place: String?
    var scene: PhotoScene?
    /// The artist of most of the era's playlist.
    var artist: String?
    /// Where the user had just come home from, such as "Japan".
    var tripName: String?

    init(
        weekday: Int? = nil, occasion: String? = nil, place: String? = nil,
        scene: PhotoScene? = nil, artist: String? = nil, tripName: String? = nil
    ) {
        self.weekday = weekday
        self.occasion = occasion
        self.place = place
        self.scene = scene
        self.artist = artist
        self.tripName = tripName
    }

    /// What the date alone says. `coordinate` is where the photos were taken.
    init(date: Date, coordinate: Coordinate?, calendar: Calendar, config: EraBuildConfig = .standard) {
        self.init()
        guard Self.isLocal(date, at: coordinate, calendar: calendar, config: config) else { return }
        let parts = calendar.dateComponents([.weekday, .month, .day], from: date)
        weekday = parts.weekday
        occasion = Self.occasions[[parts.month!, parts.day!]]
    }

    var hasPlaceOrTrip: Bool { place != nil || tripName != nil }

    // MARK: - Which eras

    /// Whether an era is over and all its photos are from one day at home.
    static func isOneDay(_ draft: EraDraft, byID: [String: PhotoMoment], calendar: Calendar) -> Bool {
        guard draft.kind == .home, !draft.isCurrent, let last = draft.momentIDs.last.flatMap({ byID[$0]?.end }) else { return false }
        return calendar.isDate(draft.start, inSameDayAs: last)
    }

    // MARK: - Dates

    /// Fixed dates, by month and day.
    private static let occasions: [[Int]: String] = [
        [1, 1]: "New Year's Day", [2, 14]: "Valentine's Day", [10, 31]: "Halloween",
        [12, 24]: "Christmas Eve", [12, 25]: "Christmas Day", [12, 26]: "Boxing Day", [12, 31]: "New Year's Eve"
    ]
    static var allOccasions: [String] { occasions.values.sorted() }

    /// Whether the calendar's time zone is close to the local time at
    /// `coordinate`, going by its longitude (15° an hour). Assumed when
    /// there's no location.
    static func isLocal(_ date: Date, at coordinate: Coordinate?, calendar: Calendar, config: EraBuildConfig = .standard) -> Bool {
        guard let coordinate else { return true }
        let zone = Double(calendar.timeZone.secondsFromGMT(for: date)) / 3600
        let difference = abs((zone - coordinate.longitude / 15).remainder(dividingBy: 24))
        return difference <= config.dayTimeZoneSlack
    }

    // MARK: - Place

    /// Where most of the day's photos were taken: the location of its located
    /// moment with the most photos, or the first of several.
    static func coordinate(of draft: EraDraft, byID: [String: PhotoMoment]) -> Coordinate? {
        var best: PhotoMoment?
        for moment in draft.momentIDs.compactMap({ byID[$0] }) where moment.coordinate != nil {
            if moment.photoIDs.count > (best?.photoIDs.count ?? 0) { best = moment }
        }
        return best?.coordinate
    }

    /// The trip the user came home from just before `draft`, if any.
    ///
    /// Goes by when the trip ended, not by its last photo: photos can leave
    /// the library (or Caffy's selection) after the trip was saved.
    static func tripBefore(_ draft: EraDraft, in drafts: [EraDraft], config: EraBuildConfig = .standard) -> EraDraft? {
        drafts
            .filter { $0.kind == .trip }
            .compactMap { trip in trip.end.map { (trip: trip, end: $0) } }
            .filter { $0.end <= draft.start && draft.start.timeIntervalSince($0.end) <= config.afterTripWindow }
            .max { ($0.end, $0.trip.id) < ($1.end, $1.trip.id) }?
            .trip
    }

    // MARK: - Photos

    /// Up to `limit` of the day's photos, spread evenly over it.
    static func photosToClassify(of draft: EraDraft, byID: [String: PhotoMoment], limit: Int) -> [String] {
        let photos = draft.momentIDs.compactMap { byID[$0]?.photoIDs }.flatMap { $0 }
        guard photos.count > limit else { return photos }
        return (0..<limit).map { photos[$0 * photos.count / limit] }
    }

    // MARK: - Music

    /// The artist of at least half of `songs`, when there are enough of them.
    /// Ties go to the one that comes first.
    ///
    /// `credits` is every artist credit in the library, to tell a guest from a
    /// duo: "Bonobo & Rhye" counts for Bonobo when there are songs by "Bonobo"
    /// alone, while "Above & Beyond" stays whole.
    static func artist(of songs: [Song], credits: Set<String>, config: EraBuildConfig = .standard) -> String? {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for song in songs {
            let name = leadArtist(of: song.artist, credits: credits)
            if counts[name] == nil { order.append(name) }
            counts[name, default: 0] += 1
        }
        guard let most = counts.values.max(), most >= config.dayArtistMinSongs,
              Double(most) / Double(songs.count) >= config.dayArtistShare
        else { return nil }
        return order.first { counts[$0] == most && !$0.isEmpty }
    }

    static func leadArtist(of credit: String, credits: Set<String>) -> String {
        [" & ", ", ", " feat. "]
            .compactMap { credit.range(of: $0).map { String(credit[..<$0.lowerBound]) } }
            .filter(credits.contains)
            .min { $0.count < $1.count } ?? credit
    }
}
