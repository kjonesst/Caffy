import Foundation

/// The eight onboarding screens, in order.
enum OnboardingStep: Int, CaseIterable {
    case welcome
    case problem
    case howItWorks
    case privacy
    case music
    case photos
    case notifications
    case ready

    /// Everything except the first and last screens can go back.
    var allowsBack: Bool { self != .welcome && self != .ready }

    /// The explainer screens can skip straight to the permission asks.
    var allowsSkip: Bool { [.problem, .howItWorks, .privacy].contains(self) }

    /// Place in the flow, from 1. The main button shows it as its fill.
    var position: Int { rawValue + 1 }
    static var count: Int { allCases.count }

    var next: OnboardingStep? { OnboardingStep(rawValue: rawValue + 1) }
    var previous: OnboardingStep? { OnboardingStep(rawValue: rawValue - 1) }

    /// DEBUG only: the `-onboardingStep <1–8>` launch argument opens that step,
    /// so a single screen can be checked without tapping through the flow.
    static var launchStep: OnboardingStep {
        #if DEBUG
        let number = UserDefaults.standard.integer(forKey: "onboardingStep")
        return OnboardingStep(rawValue: number - 1) ?? .welcome
        #else
        return .welcome
        #endif
    }
}
