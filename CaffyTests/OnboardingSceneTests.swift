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
}
