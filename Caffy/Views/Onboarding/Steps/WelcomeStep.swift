import SwiftData
import SwiftUI

/// Step 1: the memory burst, Caffy's name, and the promise.
struct WelcomeStep: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(\.topCovers) private var topCovers
    @Query(sort: \Era.startDate, order: .reverse) private var eras: [Era]

    var body: some View {
        // On a first run there are no eras. When onboarding is replayed, covers
        // from the newest ones come first.
        let covers = BurstArtwork.covers(own: BurstArtwork.recentCovers(in: eras, count: TopCovers.needed), chart: topCovers)
        OnboardingLayout(
            title: OnboardingCopy.Welcome.appName,
            message: OnboardingCopy.Welcome.headline,
            prominence: .hero,
            visualMinHeight: OnboardingStyle.heroMinHeight,
            primary: OnboardingAction(title: OnboardingCopy.Welcome.button, systemImage: "arrow.right", action: model.next)
        ) {
            MemoryBurst(
                photo: .image(StarterPhoto.sunset),
                artwork: covers[0],
                tipArtwork: Array(covers.dropFirst())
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
