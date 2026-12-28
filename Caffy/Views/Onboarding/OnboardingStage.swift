import SwiftUI

/// The space a step leaves at the top for its scene. `OnboardingLayout` hands
/// it up, so the paper's edge can follow it, also while the page scrolls.
struct OnboardingSceneSpace {
    let step: OnboardingStep
    let bounds: Anchor<CGRect>
}

struct OnboardingSceneSpaceKey: PreferenceKey {
    static let defaultValue: [OnboardingSceneSpace] = []

    static func reduce(value: inout [OnboardingSceneSpace], nextValue: () -> [OnboardingSceneSpace]) {
        value += nextValue()
    }
}

/// What's behind the steps: one sheet of paper for the whole flow, and the
/// drawn scenes behind it.
///
/// On most steps the paper covers the screen. On a step with a scene it slides
/// down to uncover the drawing, which stands still in its place. From one
/// scene to the next, the old drawing sinks behind the paper and the new one
/// comes up from there. With Reduce Motion, everything only cross-fades.
struct OnboardingStage: View {
    /// Where each step wants its scene. Two steps may offer while they fade.
    let spaces: [OnboardingSceneSpace]
    /// The step whose buttons are showing.
    let buttonsStep: OnboardingStep?

    @Environment(OnboardingModel.self) private var model
    @Environment(PermissionsManager.self) private var permissions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read out here, since the stage itself ignores the safe area.
        GeometryReader { screen in
            stage(safeAreaTop: screen.safeAreaInsets.top)
                .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }

    private func stage(safeAreaTop: Double) -> some View {
        GeometryReader { proxy in
            let space = spaces.last { $0.step == model.step }
            ZStack {
                OnboardingStageLayers(
                    step: model.step,
                    buttonsStep: buttonsStep,
                    scene: OnboardingScene(step: model.step, permissions: permissions),
                    arrival: arrival,
                    space: space.map { proxy[$0.bounds] } ?? .zero,
                    size: proxy.size,
                    safeAreaTop: safeAreaTop
                )
                // A new stage for every step fades as a whole.
                .id(reduceMotion ? model.step : nil)
                .transition(.opacity)
            }
            .animation(reduceMotion ? OnboardingStyle.calmStepAnimation : nil, value: model.step)
        }
    }

    private var arrival: OnboardingScene.Arrival {
        guard let previous = model.previousStep else { return .opening }
        return OnboardingScene(step: previous, permissions: permissions) == nil ? .uncovered : .swapped
    }
}

private struct OnboardingStageLayers: View {
    let step: OnboardingStep
    let buttonsStep: OnboardingStep?
    let scene: OnboardingScene?
    let arrival: OnboardingScene.Arrival
    /// The scene's place, from the top of the screen.
    let space: CGRect
    let size: CGSize
    let safeAreaTop: Double

    /// Keeps the sky as it is while the paper covers it.
    @State private var lastScene: OnboardingScene?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            sky
            ZStack(alignment: .top) {
                birds
                if let scene { drawing(scene) }
            }
            // A drawing on its way out keeps the transition it came with, so
            // whether it sinks now or waits to be covered is up to this.
            .animation(leaving, value: scene?.kind)
            paper
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .onChange(of: scene, initial: true) { _, scene in
            if let scene { lastScene = scene }
        }
    }

    private var leaving: Animation? {
        guard !reduceMotion else { return nil }
        return scene == nil ? OnboardingStyle.sceneCoveredAnimation : OnboardingStyle.sceneSinkAnimation
    }

    // MARK: Sky

    private var sky: some View {
        let colors = SceneColors.colors(for: colorScheme)
        let shown = scene ?? lastScene
        return ZStack {
            shown?.sky(in: colors) ?? OnboardingStyle.palette(for: colorScheme).base
            if colorScheme == .dark {
                // Part of the sky: a drawing sinks in front of them.
                NightSky(isTwinkling: scene?.hasStars == true)
                    .opacity(shown?.hasStars == true ? 1 : 0)
            }
        }
        .animation(arrival == .swapped && !reduceMotion ? OnboardingStyle.skyAnimation : nil, value: scene?.kind)
    }

    // MARK: Birds

    /// One pair for the beach and the step after it, so between the two they
    /// fly from one place to the other. To or from any other step they come
    /// and go with the beach.
    @ViewBuilder private var birds: some View {
        if colorScheme == .light, let scene, let place = scene.birds(in: space, safeAreaTop: safeAreaTop) {
            SkyBirds(place: place)
                // Like the paper: only a new step flies them.
                .animation(reduceMotion ? nil : OnboardingStyle.birdsAnimation, value: step)
                .frame(width: size.width, height: size.height)
                .transition(.asymmetric(insertion: entrance(of: scene), removal: .move(edge: .bottom)))
        }
    }

    // MARK: Drawing

    private func drawing(_ scene: OnboardingScene) -> some View {
        scene.drawing(arrival: arrival)
            .frame(width: size.width, height: space.height)
            .offset(y: space.minY)
            // As tall as the screen, so it sinks all the way behind the paper.
            .frame(height: size.height, alignment: .top)
            .id(scene.kind)
            .transition(.asymmetric(insertion: entrance(of: scene), removal: .move(edge: .bottom)))
    }

    private func entrance(of scene: OnboardingScene) -> AnyTransition {
        guard arrival == .swapped, !scene.bringsItselfIn, !reduceMotion else { return .identity }
        return .move(edge: .bottom).animation(OnboardingStyle.sceneRiseAnimation)
    }

    // MARK: Paper

    /// Just above the screen when the paper covers all of it.
    private var paperTop: Double {
        max(space.maxY, 0) - OnboardingStyle.sceneLineWidth
    }

    private var paper: some View {
        OnboardingBackground()
            .frame(width: size.width, height: size.height + OnboardingStyle.sceneLineWidth)
            .clipped()
            .overlay(alignment: .top) {
                OnboardingStyle.palette(for: colorScheme).line.frame(height: OnboardingStyle.sceneLineWidth)
            }
            .offset(y: paperTop)
            // Only a new step slides it. Otherwise it keeps up with the page:
            // when it scrolls, and while a permission answer moves the text,
            // since `space` is already measured partway through that move.
            .animation(reduceMotion ? nil : OnboardingStyle.paperAnimation, value: step)
            // The new step's buttons follow a moment later. When they're taller
            // or shorter, the page makes room, and that's part of the slide.
            .animation(reduceMotion ? nil : OnboardingStyle.paperAnimation, value: buttonsStep)
    }
}
