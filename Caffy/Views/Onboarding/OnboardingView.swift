import SwiftData
import SwiftUI

/// Holds the onboarding steps: the top bar (Back, Skip), the current step, the
/// buttons, and the calm transition between steps. The paper and the drawn
/// scenes behind them all are one `OnboardingStage`.
///
/// The buttons stay put while the steps change behind them, so the main
/// button's sun can roll on from one step to the next.
struct OnboardingView: View {
    @State private var model: OnboardingModel
    /// The current step's buttons, handed up by its `OnboardingLayout`.
    @State private var actions: OnboardingActions?
    @State private var topCovers = TopCovers.shared
    /// How big onboarding is, which decides the covers' sizes. `nil` until it's measured.
    @State private var size: CGSize?
    /// The buttons glow in after the launch splash, which only leads to Welcome.
    private let glowsIn: Bool

    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(PermissionsManager.self) private var permissions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    init(
        startingAt step: OnboardingStep = .welcome,
        arriving direction: OnboardingModel.Direction = .forward,
        onFinish: @escaping () -> Void = {}
    ) {
        _model = State(initialValue: OnboardingModel(step: step, direction: direction, onFinish: onFinish))
        glowsIn = step == .welcome
    }

    var body: some View {
        ZStack {
            stepView
                // Inside the id, so a step on its way out keeps its own.
                .environment(\.onboardingStep, model.step)
                .id(model.step)
                .transition(transition)
        }
        .onPreferenceChange(OnboardingActionsKey.self) { offered in
            // While steps cross-fade both offer theirs.
            guard let current = offered.last(where: { $0.step == model.step }) else { return }
            actions = current
        }
        .safeAreaBar(edge: .bottom) {
            if OnboardingButtonBar.isPinned(at: dynamicTypeSize), let actions { pinnedButtons(actions) }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if showsTopBar { topBar }
        }
        .animation(stepAnimation, value: model.step)
        .backgroundPreferenceValue(OnboardingSceneSpaceKey.self) {
            OnboardingStage(spaces: $0, buttonsStep: actions?.step)
        }
        .environment(model)
        .environment(\.topCovers, topCovers.covers)
        .task { await permissions.refresh() }
        // Starts behind the launch splash, so the covers are usually in place
        // before anyone sees them.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .task(id: size == nil) {
            guard let size else { return }
            await topCovers.load(sides: TopCovers.sides(in: size, displayScale: displayScale))
        }
        // Coming back from Settings: pick up anything the user changed there.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await permissions.refresh() }
            }
        }
    }

    @ViewBuilder private var stepView: some View {
        switch model.step {
        case .welcome: WelcomeStep()
        case .problem: ProblemStep()
        case .howItWorks: HowItWorksStep()
        case .privacy: PrivacyStep()
        case .music: MusicStep()
        case .photos: PhotosStep()
        case .notifications: NotificationsStep()
        case .ready: ReadyStep()
        }
    }

    /// The new step slides in a little from the side it's coming from, while
    /// the old one fades. When the paper slides instead, the new step fades in
    /// once it has landed. With Reduce Motion, both only fade.
    private var transition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        if movesPaper {
            return .asymmetric(insertion: .opacity.animation(OnboardingStyle.textInAnimation), removal: .opacity)
        }
        let slide = model.direction == .forward ? OnboardingStyle.stepSlide : -OnboardingStyle.stepSlide
        return .asymmetric(
            insertion: .offset(x: slide).combined(with: .opacity),
            removal: .opacity
        )
    }

    private var stepAnimation: Animation {
        if reduceMotion { return OnboardingStyle.calmStepAnimation }
        return movesPaper ? OnboardingStyle.textOutAnimation : OnboardingStyle.stepAnimation
    }

    /// Whether the last move was to or from a step with a scene, which slides
    /// the paper (see `OnboardingStage`).
    private var movesPaper: Bool {
        guard let previous = model.previousStep else { return false }
        return [previous, model.step].contains { OnboardingScene(step: $0, permissions: permissions) != nil }
    }

    /// On Welcome, the buttons glow in as the message finishes rolling in. The
    /// halo they keep there fades on the next step.
    @ViewBuilder private func pinnedButtons(_ actions: OnboardingActions) -> some View {
        let bar = OnboardingButtonBar(actions: actions)
            .animation(OnboardingStyle.statusAnimation, value: actions.secondary)
        if glowsIn {
            bar.caffyGlowIn(delay: 0.75, color: actions.step == .welcome ? .caffyGlow : .clear)
        } else {
            bar
        }
    }

    // MARK: Top bar

    private var showsTopBar: Bool {
        model.step.allowsBack || model.step.allowsSkip
    }

    private var topBar: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        return HStack {
            if model.step.allowsBack {
                Button(action: model.back) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: OnboardingStyle.topBarButtonSize, height: OnboardingStyle.topBarButtonSize)
                        .contentShape(.circle)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text(OnboardingCopy.Common.back))
                .accessibilityShowsLargeContentViewer {
                    Label { Text(OnboardingCopy.Common.back) } icon: { Image(systemName: "chevron.left") }
                }
            }
            Spacer()
            if model.step.allowsSkip {
                Button(action: model.skipToPermissions) {
                    Text(OnboardingCopy.Common.skip)
                        .font(Theme.text(17, weight: .semibold, relativeTo: .body))
                        .padding(.horizontal, 16)
                        .frame(minHeight: OnboardingStyle.topBarButtonSize)
                        .contentShape(.capsule)
                }
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityHint(Text(OnboardingCopy.Common.skipHint))
                .accessibilityShowsLargeContentViewer()
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.title)
        // The bar stops growing at the largest standard size; a long press
        // shows it enlarged instead.
        .dynamicTypeSize(...OnboardingStyle.topBarMaxTypeSize)
        .frame(minHeight: OnboardingStyle.topBarButtonSize)
        .padding(.horizontal, OnboardingStyle.topBarHorizontalPadding)
        .padding(.top, 4)
    }
}

// MARK: - Previews

/// Sets up onboarding previews, which don't run `CaffyApp`: loads Caffy's
/// fonts, provides a fake `PermissionsManager` that hasn't asked yet, and an
/// empty database (the steps that show covers query eras, as on a first
/// run). A preview can provide its own manager to show a different outcome.
struct OnboardingPreview: PreviewModifier {
    static func makeSharedContext() async throws -> ModelContainer {
        Theme.registerFonts()
        return try CaffyStore.makeContainer(inMemory: true)
    }

    func body(content: Content, context: ModelContainer) -> some View {
        content
            .environment(PermissionsManager(client: PreviewPermissionsClient.notAsked))
            .modelContainer(context)
    }
}

extension PreviewTrait where T == Preview.ViewTraits {
    static var onboarding: Self { .modifier(OnboardingPreview()) }
}

#Preview("Whole flow", traits: .onboarding) {
    OnboardingView()
}

#Preview("Whole flow, dark", traits: .onboarding) {
    OnboardingView()
        .preferredColorScheme(.dark)
}
