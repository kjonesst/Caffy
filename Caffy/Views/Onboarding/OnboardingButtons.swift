import SwiftUI

/// A button on an onboarding step.
struct OnboardingAction {
    let title: LocalizedStringResource
    var systemImage: String? = nil
    var hint: LocalizedStringResource? = nil
    let action: () -> Void
}

/// Compared by what they show. What they do reads the model and the
/// permissions when tapped, so an earlier copy does the same thing.
extension OnboardingAction: Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.systemImage == b.systemImage && a.hint == b.hint
    }
}

/// One step's buttons. `OnboardingLayout` hands them up to `OnboardingView`,
/// which draws them once for the whole flow.
struct OnboardingActions: Equatable {
    let step: OnboardingStep
    let primary: OnboardingAction
    let secondary: OnboardingAction?
}

struct OnboardingActionsKey: PreferenceKey {
    static let defaultValue: [OnboardingActions] = []

    static func reduce(value: inout [OnboardingActions], nextValue: () -> [OnboardingActions]) {
        value += nextValue()
    }
}

extension EnvironmentValues {
    /// The step a view belongs to. Unlike `OnboardingModel.step`, it doesn't
    /// change for a step that is fading out.
    @Entry var onboardingStep = OnboardingStep.welcome
}

/// The main button, and a quieter one under it when the step has one.
struct OnboardingButtonBar: View {
    let actions: OnboardingActions

    /// The buttons stay pinned at the bottom, except at accessibility text
    /// sizes, where they'd cover a third of the screen. There they come last
    /// in the scrolling page instead.
    static func isPinned(at size: DynamicTypeSize) -> Bool { !size.isAccessibilitySize }

    var body: some View {
        VStack(spacing: OnboardingStyle.buttonSpacing) {
            OnboardingProgressButton(action: actions.primary, step: actions.step)
                // Its face, shadow and label move as one when the button below comes or goes.
                .geometryGroup()
            if let secondary = actions.secondary {
                OnboardingSecondaryButton(action: secondary)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, OnboardingStyle.horizontalPadding)
        .padding(.top, OnboardingStyle.buttonAreaTopPadding)
        .padding(.bottom, OnboardingStyle.buttonAreaBottomPadding)
    }
}

/// A quieter text button under the main one.
struct OnboardingSecondaryButton: View {
    let action: OnboardingAction

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action.action) {
            Label {
                Text(action.title)
            } icon: {
                if let systemImage = action.systemImage {
                    Image(systemName: systemImage)
                }
            }
            .font(Theme.text(17, weight: .semibold, relativeTo: .body))
            .foregroundStyle(OnboardingStyle.palette(for: colorScheme).title)
            .frame(maxWidth: .infinity, minHeight: OnboardingStyle.secondaryButtonMinHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(action.hint.map { Text($0) } ?? Text(verbatim: ""))
    }
}
