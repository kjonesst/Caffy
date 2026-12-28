import Foundation
import SwiftUI

/// What the era reveal needs to know about one era, copied out of the
/// database so a sync can't change it halfway through the animation.
nonisolated struct RevealedEra: Equatable, Sendable {
    let startDate: Date
    let isCurrent: Bool
    /// The era's newest photo, as on the Library's prints.
    let photoID: String?
    /// Picks the placeholder's tone when there's no photo.
    let seed: String
    let palette: EraPalette

    init(startDate: Date, isCurrent: Bool, photoID: String?, seed: String, palette: EraPalette) {
        self.startDate = startDate
        self.isCurrent = isCurrent
        self.photoID = photoID
        self.seed = seed
        self.palette = palette
    }

    init(_ era: Era) {
        self.init(
            startDate: era.startDate, isCurrent: era.isCurrent,
            photoID: era.newestMoment?.photoAssetIdentifier, seed: era.title, palette: era.palette
        )
    }
}

/// Which eras the reveal throws out of the burst, in what order, and where
/// each one goes.
///
/// Only `maxLanded` prints stay on screen, spread evenly over the user's
/// eras. The rest fly past, so a long history still feels long.
nonisolated struct EraRevealPlan: Equatable, Sendable {
    enum Landing: Equatable, Sendable {
        /// Stays, at a place in the collage and a tilt in degrees.
        case spot(UnitPoint, tilt: Double)
        /// Flies off the screen, in this direction in radians.
        case past(angle: Double)
    }

    struct Print: Equatable, Sendable, Identifiable {
        /// Its place in the order they're thrown, from 0.
        let id: Int
        let era: RevealedEra
        let landing: Landing
        /// The date shown while this is the newest print out.
        let label: String

        var lands: Bool { if case .spot = landing { true } else { false } }
    }

    /// Oldest first. The last is the newest era, which becomes Home's first card.
    let prints: [Print]
    /// Seconds from one print to the next.
    let interval: Double

    static let maxLanded = 12
    static let maxFlyingPast = 24
    /// With fewer eras than this there's no parade: only the newest comes out.
    static let minimumForParade = 3
    static let throwTime = 2.0
    static let longestInterval = 0.26

    /// Where prints land, in the order they're thrown. Each is well away from
    /// the one before, so any number of them looks spread out. The newest
    /// era goes in the middle, over the others.
    private static let spots: [(point: UnitPoint, tilt: Double)] = [
        (UnitPoint(x: 0.10, y: 0.10), -7), (UnitPoint(x: 0.90, y: 0.86), 6),
        (UnitPoint(x: 0.88, y: 0.08), 5), (UnitPoint(x: 0.12, y: 0.90), -4),
        (UnitPoint(x: 0.02, y: 0.50), 6), (UnitPoint(x: 0.98, y: 0.47), -6),
        (UnitPoint(x: 0.50, y: 0.02), -3), (UnitPoint(x: 0.52, y: 0.98), 4),
        (UnitPoint(x: 0.22, y: 0.31), 8), (UnitPoint(x: 0.80, y: 0.67), -8),
        (UnitPoint(x: 0.76, y: 0.28), -5)
    ]
    private static let newestSpot = Landing.spot(.center, tilt: -3)

    /// `nil` when there are no eras to show.
    ///
    /// - Parameter eras: oldest first.
    init?(eras: [RevealedEra], calendar: Calendar = .current, locale: Locale = .current) {
        guard let newest = eras.last, let oldest = eras.first else { return nil }
        let older = eras.count < Self.minimumForParade ? [] : Array(eras.dropLast())
        let landing = Set(Self.spread(Self.maxLanded - 1, over: Array(older.indices)))
        let passing = Set(Self.spread(Self.maxFlyingPast, over: older.indices.filter { !landing.contains($0) }))

        // A short history would show the same year over and over.
        let years = calendar.component(.year, from: newest.startDate) - calendar.component(.year, from: oldest.startDate)
        var format: Date.FormatStyle = years < 2 ? .dateTime.month(.abbreviated).year() : .dateTime.year()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = locale
        // Only the last can be "Now": a trip can start after the era the user
        // is living through, and the dates mustn't go back from now.
        func label(_ era: RevealedEra, isLast: Bool = false) -> String {
            isLast && era.isCurrent ? String(localized: "Now") : era.startDate.formatted(format)
        }

        var prints: [Print] = []
        var landed = 0
        for index in older.indices {
            let place: Landing
            if landing.contains(index) {
                let spot = Self.spots[landed]
                place = .spot(spot.point, tilt: spot.tilt)
                landed += 1
            } else if passing.contains(index) {
                // The golden angle, so no two in a row go the same way.
                place = .past(angle: Double(index) * 2.39996)
            } else {
                continue
            }
            prints.append(Print(id: prints.count, era: older[index], landing: place, label: label(older[index])))
        }
        prints.append(Print(id: prints.count, era: newest, landing: Self.newestSpot, label: label(newest, isLast: true)))
        self.prints = prints
        interval = min(Self.longestInterval, Self.throwTime / Double(prints.count))
    }

    /// Up to `count` of `items`, evenly spaced, with the first and last kept.
    private static func spread(_ count: Int, over items: [Int]) -> [Int] {
        guard items.count > count else { return items }
        let step = Double(items.count - 1) / Double(count - 1)
        return (0..<count).map { items[Int((Double($0) * step).rounded())] }
    }
}
