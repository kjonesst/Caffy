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

    /// Only the paper and the drawings move between Photos and Notifications.
    @Test func notificationsKeepThePhotosSky() {
        #expect(Self.scene(.notifications, .allGranted) == .lockScreen)
        #expect(OnboardingScene.lockScreen.hasStars == OnboardingScene.sunset.hasStars)
        for scheme in [ColorScheme.light, .dark] {
            let colors = SceneColors.colors(for: scheme)
            #expect(OnboardingScene.lockScreen.sky(in: colors) == OnboardingScene.sunset.sky(in: colors))
        }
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

    /// The beach's birds stay for the lock screen, up in the corner.
    @Test func birdsFlyFromTheBeachToTheCorner() throws {
        let space = CGRect(x: 0, y: 0, width: 390, height: 400)
        let beach = try #require(OnboardingScene.sunset.birds(in: space, safeAreaTop: 47))
        let corner = try #require(OnboardingScene.lockScreen.birds(in: space, safeAreaTop: 47))
        #expect(space.contains(beach.center))
        #expect(corner.center.y < beach.center.y)
        #expect(corner.center.x < space.width / 2)
        #expect(OnboardingScene.road.birds(in: space, safeAreaTop: 47) == nil)
        #expect(OnboardingScene.crowd.birds(in: space, safeAreaTop: 47) == nil)
    }

    @Test func onlyOutdoorScenesHaveStars() {
        #expect(OnboardingScene.road.hasStars)
        #expect(OnboardingScene.sunset.hasStars)
        #expect(OnboardingScene.lockScreen.hasStars)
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
