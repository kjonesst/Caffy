import SwiftUI

/// The listen button's label, which swaps letter by letter, left → right,
/// whenever it changes: the old letters slide out to the right and blur away,
/// first letter first, and the new ones slide in from the left one after
/// another with a little overshoot.
///
/// It's still one `Text`, drawn by `SlideTextRenderer`, so line limits and
/// `minimumScaleFactor` work as usual.
struct SlideText: View {
    let title: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Text(title)
                .id(title)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(SlideTextTransition()))
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .linear(duration: SlideTextTransition.appearDuration), value: title)
    }
}

/// Moves `SlideTextRenderer` through a label's arrival or departure.
struct SlideTextTransition: Transition {
    /// Long enough for the slowest arrival: the head start, the stagger, and
    /// the last letter's own spring.
    static let appearDuration = SlideTextRenderer.appearDelay + SlideTextRenderer.appearStaggerBudget
        + SlideTextRenderer.appearLetterDuration
    static let disappearDuration = SlideTextRenderer.disappearStaggerBudget + SlideTextRenderer.disappearLetterDuration

    static var properties: TransitionProperties { TransitionProperties(hasMotion: true) }

    func body(content: Content, phase: TransitionPhase) -> some View {
        let renderer = SlideTextRenderer(
            appear: phase == .willAppear ? 0 : 1,
            disappear: phase == .didDisappear ? 1 : 0
        )
        let duration = phase == .didDisappear ? Self.disappearDuration : Self.appearDuration
        content.transaction { transaction in
            if !transaction.disablesAnimations {
                transaction.animation = .linear(duration: duration)
            }
        } body: { view in
            view.textRenderer(renderer)
        }
    }
}

/// Draws a label's letters at their own point in a slide, each starting a
/// little after the one to its left.
struct SlideTextRenderer: TextRenderer, Animatable {
    /// 0 before arriving, 1 once every letter is in place.
    var appear: Double
    /// 0 while shown, 1 once every letter has left.
    var disappear: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(appear, disappear) }
        set {
            appear = newValue.first
            disappear = newValue.second
        }
    }

    // Arriving: a head start for the old letters to begin leaving, then each
    // letter springs in from the left, 25ms after the one before it.
    static let appearDelay = 0.08
    static let appearStagger = 0.025
    /// Long labels share this much time between their letters' starts.
    static let appearStaggerBudget = 0.45
    static let appearLetterDuration = 0.35
    static let appearFromX = -14.0
    static let appearBlur = 6.0
    private static let appearSpring = Spring(duration: appearLetterDuration, bounce: 0.3)

    // Leaving: each letter slides right and blurs out, 20ms after the one before.
    static let disappearStagger = 0.02
    static let disappearStaggerBudget = 0.25
    static let disappearLetterDuration = 0.18
    static let disappearToX = 10.0
    static let disappearBlur = 3.0

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let letters = layout.flatMap { line in line.flatMap { run in run } }
        let count = letters.count
        let spacing = max(count - 1, 1)
        let appearStagger = min(Self.appearStagger, Self.appearStaggerBudget / Double(spacing))
        let disappearStagger = min(Self.disappearStagger, Self.disappearStaggerBudget / Double(spacing))
        let appearTime = appear * SlideTextTransition.appearDuration
        let disappearTime = disappear * SlideTextTransition.disappearDuration

        for (index, letter) in letters.enumerated() {
            var letterContext = context
            var x = 0.0
            var blur = 0.0
            var opacity = 1.0

            if appear < 1 {
                let time = appearTime - Self.appearDelay - Double(index) * appearStagger
                let progress = time <= 0 ? 0 : Self.appearSpring.value(target: 1.0, time: time)
                let shown = min(1, max(0, time / (Self.appearLetterDuration * 0.6)))
                x += Self.appearFromX * (1 - progress)
                blur += Self.appearBlur * (1 - shown)
                opacity *= shown
            }
            if disappear > 0 {
                let time = disappearTime - Double(index) * disappearStagger
                let linear = min(1, max(0, time / Self.disappearLetterDuration))
                let gone = linear * linear
                x += Self.disappearToX * gone
                blur += Self.disappearBlur * gone
                opacity *= 1 - gone
            }

            guard opacity > 0.001 else { continue }
            letterContext.opacity = opacity
            if blur > 0.01 { letterContext.addFilter(.blur(radius: blur)) }
            letterContext.translateBy(x: x, y: 0)
            letterContext.draw(letter)
        }
    }
}
