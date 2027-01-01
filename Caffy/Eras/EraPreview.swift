import Foundation

/// Where the photos on an era's card were taken: the only places its title
/// can name.
///
/// The card shows an era's newest photos (`Era.newestPhotos`), which can be
/// from somewhere else than most of the era. A title naming a place they
/// don't show would look wrong beside them, however true it is of the rest.
nonisolated struct EraPreview: Equatable, Sendable {
    /// How a season's newest photo, the big one on its card, shows somewhere
    /// away from home.
    enum Visit: Equatable, Sendable {
        /// Somewhere the user kept going (`EraBuildConfig.seasonVisitMinDays`).
        case often
        /// Only a short visit, so it's one of the era's `SpareClues`.
        case once
    }

    /// The photos' locations, newest first, with one for all those within
    /// `seasonSpotRadius` of it (about a suburb). Photos without a location
    /// are left out.
    let spots: [Coordinate]
    /// Whether every photo is from home.
    let isAtHome: Bool
    /// Where the newest photo was taken, when that's away from home.
    let newestAway: Coordinate?
    /// Whether the era went to places none of the photos is from.
    var leavesPlacesOut = false
    /// Whether the photos show the spot most of a season's are from, when
    /// that's news (see `SeasonFacts.newSpots`).
    var showsMainSpot = false
    var visit: Visit?

    init(of draft: EraDraft, byID: [String: PhotoMoment], home: HomeTimeline, config: EraBuildConfig = .standard) {
        var spots: [Coordinate] = []
        var isAtHome = true
        var newestAway: Coordinate?
        for moment in Self.moments(of: draft, byID: byID) {
            guard let coordinate = moment.coordinate else { continue }
            if !home.isHome(coordinate, on: moment.start) {
                isAtHome = false
                if spots.isEmpty { newestAway = coordinate }
            }
            if !spots.contains(where: { $0.distance(to: coordinate) <= config.seasonSpotRadius }) { spots.append(coordinate) }
        }
        self.spots = spots
        self.isAtHome = isAtHome && !spots.isEmpty
        self.newestAway = newestAway
    }

    /// The moments whose photos are on the era's card, newest first, in the
    /// same order as `Era.newestPhotos`.
    static func moments(of draft: EraDraft, byID: [String: PhotoMoment]) -> [PhotoMoment] {
        draft.momentIDs.suffix(Era.cardPhotoLimit).reversed().compactMap { byID[$0] }
    }

    func shows(_ place: Coordinate, within radius: Double) -> Bool {
        spots.contains { $0.distance(to: place) <= radius }
    }
}
