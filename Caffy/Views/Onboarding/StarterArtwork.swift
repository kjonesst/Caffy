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
