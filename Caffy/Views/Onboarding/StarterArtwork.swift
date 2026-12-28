import SwiftUI

extension EnvironmentValues {
    /// Album covers for onboarding's pictures, at least `TopCovers.needed`.
    @Entry var topCovers = TopCovers.bundled
}

/// The photos onboarding shows before Caffy can see the user's own.
enum StarterPhoto {
    static let sunset = Image("StarterPhotoSunset")
    static let noodles = Image("StarterPhotoNoodles")
    static let latte = Image("StarterPhotoLatte")
    static let cake = Image("StarterPhotoCake")
    static let window = Image("StarterPhotoWindow")
}

/// The two apps onboarding's cards stand in for.
enum StarterApp {
    case photos, music

    var name: LocalizedStringResource {
        switch self {
        case .photos: OnboardingCopy.Problem.photosLabel
        case .music: OnboardingCopy.Problem.musicLabel
        }
    }

    var symbol: String {
        switch self {
        case .photos: "photo.on.rectangle.angled"
        case .music: "music.note"
        }
    }
}

/// The header on an app's card: its symbol and name. The cards are pictures,
/// so its size stays fixed at every text size.
struct StarterAppLabel: View {
    let app: StarterApp
    var size = 14.0

    var body: some View {
        Label {
            Text(app.name)
        } icon: {
            Image(systemName: app.symbol)
        }
        .font(.custom(Theme.Weight.semibold.rawValue, fixedSize: size))
        .foregroundStyle(Theme.ink)
    }
}

/// A picture cropped to fill whatever space it's given.
struct StarterPicture: View {
    let image: Image

    var body: some View {
        Color.clear
            .overlay { image.resizable().scaledToFill() }
            .clipped()
            .accessibilityHidden(true)
    }
}
