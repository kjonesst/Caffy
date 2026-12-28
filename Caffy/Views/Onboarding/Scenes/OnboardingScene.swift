import SwiftUI

/// The drawings behind the paper, one for each step that has one.
enum OnboardingScene: Equatable {
    case road
    case crowd
    case sunset
    /// The last step, when something is still off.
    case missingPrints(hasPhotos: Bool, hasMusic: Bool)

    /// What a step opens with. `nil` where the paper covers the whole screen.
    init?(step: OnboardingStep, permissions: PermissionsManager) {
        switch step {
        case .welcome, .problem, .howItWorks, .notifications:
            return nil
        case .privacy:
            self = .road
        case .music:
            self = .crowd
        case .photos:
            self = .sunset
        case .ready:
            let hasPhotos = permissions.photos.isGranted
            let hasMusic = permissions.music == .authorized
            // With everything on, the last step shows the collage instead.
            if hasPhotos && hasMusic { return nil }
            self = .missingPrints(hasPhotos: hasPhotos, hasMusic: hasMusic)
        }
    }

    /// Which drawing it is, whatever it shows.
    enum Kind { case road, crowd, sunset, missingPrints }

    var kind: Kind {
        switch self {
        case .road: .road
        case .crowd: .crowd
        case .sunset: .sunset
        case .missingPrints: .missingPrints
        }
    }

    func sky(in colors: SceneColors) -> Color {
        switch self {
        case .road: colors.roadSky
        case .crowd: colors.crowdWall
        case .sunset: colors.sunsetSky
        case .missingPrints: colors.printsWall
        }
    }

    /// Out of doors, so in dark mode there are stars. The others play in front
    /// of a wall.
    var hasStars: Bool { self == .road || self == .sunset }

    /// How a scene comes on stage.
    enum Arrival {
        /// It's the first thing shown.
        case opening
        /// The paper slides off it.
        case uncovered
        /// It takes over from another scene.
        case swapped
    }

    @ViewBuilder func drawing(arrival: Arrival) -> some View {
        switch self {
        case .road: RoadScene()
        case .crowd: CrowdScene(arrival: arrival)
        case .sunset: SunsetScene(arrival: arrival)
        case .missingPrints(let hasPhotos, let hasMusic): MissingPrintsScene(hasPhotos: hasPhotos, hasMusic: hasMusic)
        }
    }

    /// The crowd pops up person by person, so it doesn't also rise as a whole.
    var bringsItselfIn: Bool { self == .crowd }
}
