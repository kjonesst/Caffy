import SwiftUI

/// Step 1: the memory burst, Caffy's name, and the promise.
struct WelcomeStep: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(\.topCovers) private var topCovers

    var body: some View {
        OnboardingLayout(
            title: OnboardingCopy.Welcome.appName,
            message: OnboardingCopy.Welcome.headline,
            prominence: .hero,
            visualMinHeight: OnboardingStyle.heroMinHeight,
            primary: OnboardingAction(title: OnboardingCopy.Welcome.button, systemImage: "arrow.right", action: model.next)
        ) {
            // The chart's covers, even when onboarding is replayed: this page
            // comes before Caffy knows anyone's music.
            MemoryBurst(
                photo: StarterPhoto.sunset,
                artwork: topCovers[0].image,
                tipArtwork: topCovers.dropFirst().map(\.image)
            )
        }
    }
}

#Preview("Light", traits: .onboarding) {
    OnboardingView(startingAt: .welcome)
}

#Preview("Dark", traits: .onboarding) {
    OnboardingView(startingAt: .welcome)
        .preferredColorScheme(.dark)
}

#Preview("Largest text", traits: .onboarding) {
    OnboardingView(startingAt: .welcome)
        .dynamicTypeSize(.accessibility3)
}
