import SwiftUI
import Testing
@testable import Caffy

/// Which onboarding steps open with a drawn scene, and so where the paper
/// slides down.
@MainActor
struct OnboardingSceneTests {
    private static func scene(_ step: OnboardingStep, _ client: PreviewPermissionsClient = .notAsked) -> OnboardingScene? {
        OnboardingScene(step: step, permissions: PermissionsManager(client: client))
    }

    @Test func paperCoversTheFirstThreeSteps() {
        #expect(Self.scene(.welcome) == nil)
        #expect(Self.scene(.problem) == nil)
        #expect(Self.scene(.howItWorks) == nil)
    }

    /// Its lock screen stands on the paper.
    @Test func notificationsHaveNoScene() {
        #expect(Self.scene(.notifications, .allGranted) == nil)
    }

    @Test func middleStepsHaveTheirOwnScene() {
        #expect(Self.scene(.privacy) == .road)
        #expect(Self.scene(.music) == .crowd)
        #expect(Self.scene(.photos) == .sunset)
    }

    @Test func lastStepOnlyHasASceneWhenSomethingIsOff() {
        #expect(Self.scene(.ready, .allGranted) == nil)
        #expect(Self.scene(.ready, .photosLimited) == nil)
        #expect(Self.scene(.ready, .photosDenied) == .missingPrints(hasPhotos: false, hasMusic: true))
        #expect(Self.scene(.ready, .photosOnly) == .missingPrints(hasPhotos: true, hasMusic: false))
        #expect(Self.scene(.ready, .nothingGranted) == .missingPrints(hasPhotos: false, hasMusic: false))
    }

    @Test func modelRemembersWhereItCameFrom() {
        let model = OnboardingModel(step: .howItWorks)
        #expect(model.previousStep == nil)
        model.next()
        #expect(model.previousStep == .howItWorks)
        model.back()
        #expect(model.previousStep == .privacy)
        model.skipToPermissions()
        #expect(model.step == .music)
        #expect(model.previousStep == .howItWorks)
    }

    /// A move that goes nowhere leaves it alone.
    @Test func modelKeepsPreviousStepWhenItCannotMove() {
        let model = OnboardingModel(step: .ready)
        model.next()
        model.back()
        #expect(model.previousStep == nil)
    }

    @Test func notificationsComeBetweenPhotosAndTheEnd() {
        let model = OnboardingModel(step: .photos)
        model.next()
        #expect(model.step == .notifications)
        model.back()
        #expect(model.step == .photos)
        model.next(skipping: .notifications)
        #expect(model.step == .ready)
        #expect(model.previousStep == .photos)
    }

    /// Skipping only passes over the step that's next.
    @Test func skippingAnotherStepChangesNothing() {
        let model = OnboardingModel(step: .music)
        model.next(skipping: .notifications)
        #expect(model.step == .photos)
    }

    @Test func onlyOutdoorScenesHaveStars() {
        #expect(OnboardingScene.road.hasStars)
        #expect(OnboardingScene.sunset.hasStars)
        #expect(!OnboardingScene.crowd.hasStars)
        #expect(!OnboardingScene.missingPrints(hasPhotos: false, hasMusic: false).hasStars)
    }

    @Test(arguments: [CGSize(width: 390, height: 844), CGSize(width: 950, height: 668)])
    func starsAreTheSameEveryTimeAndStayInTheSky(size: CGSize) {
        let stars = NightStar.field(in: size)
        #expect(stars == NightStar.field(in: size))
        #expect(stars.count > 60)
        #expect(stars.contains { $0.hasPoints } && stars.contains { !$0.hasPoints })
        let sky = CGRect(origin: .zero, size: size)
        #expect(stars.allSatisfy { sky.contains($0.center) })
        #expect(NightStar.field(in: .zero).isEmpty)
    }
}
