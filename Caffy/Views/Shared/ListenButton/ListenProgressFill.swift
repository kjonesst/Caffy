import SwiftUI

/// The listen button's progress bar: a fill that grows left → right behind
/// the label while a playlist is made.
///
/// Publishing reports only which step it's on (`PublishStep`), so the fill:
/// - creeps from the step's start toward its milestone, slowing as it goes,
///   and never quite reaching it;
/// - eases forward to the milestone when the step finishes;
/// - once a step has run `PublishStep.stallFactor` times longer than expected,
///   breathes at its front edge (grows, then shrinks back) to show it's still
///   working;
/// - fills to the end when the playlist is ready, and empties right → left
///   when it fails.
///
/// Every value is worked out from the time, so a step change mid-creep
/// carries on smoothly from wherever the fill was.
struct ListenProgressFill: View {
    let phase: ListenDisplay.Phase
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where the fill was when the phase last changed, and when that was.
    @State private var from = 0.0
    @State private var changedAt = Date.distantPast
    /// Keeps the timeline running while the fill eases to a new target.
    @State private var isEasing = false
    /// A finished bar fades away where it is, rather than shrinking back
    /// right → left, so all motion after success still reads left → right.
    @State private var fadesOut = false

    /// Share of the gap to the next milestone the creep covers, at most.
    private static let creepShare = 0.85
    /// How far the stalled front edge reaches, as a share of the width.
    private static let pulseReach = 0.06
    /// One grow-and-shrink of the stalled front edge, in seconds.
    private static let pulsePeriod = 1.1

    private var isLoading: Bool {
        if case .loading = phase { true } else { false }
    }

    var body: some View {
        TimelineView(.animation(paused: !isLoading && !isEasing)) { timeline in
            let fraction = fadesOut ? from : Self.fraction(
                phase: phase, from: from, changedAt: changedAt, at: timeline.date, reduceMotion: reduceMotion
            )
            let fade = fadesOut ? 1 - min(1, max(0, timeline.date.timeIntervalSince(changedAt) / 0.25)) : 1
            GeometryReader { geometry in
                Rectangle()
                    .fill(color)
                    .frame(width: geometry.size.width * fraction)
            }
            .opacity(fade)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: phase) { old, new in
            let now = Date.now
            from = fadesOut ? 0 : Self.fraction(phase: old, from: from, changedAt: changedAt, at: now, reduceMotion: reduceMotion)
            fadesOut = old == .finished && Self.target(of: new, at: now, reduceMotion: reduceMotion) == 0
                && !(new == .problem)
            if fadesOut { from = 1 }
            changedAt = now
            isEasing = true
        }
        .task(id: changedAt) {
            try? await Task.sleep(for: .seconds(Self.easeDuration(to: phase) + 0.05))
            if !Task.isCancelled { isEasing = false }
        }
    }

    /// How long the fill takes to reach a new target: quick for a step, a
    /// little longer to empty after a failure.
    private static func easeDuration(to phase: ListenDisplay.Phase) -> Double {
        if case .problem = phase { 0.3 } else { 0.25 }
    }

    /// How full the bar is at `date`, from 0 to 1.
    static func fraction(
        phase: ListenDisplay.Phase, from: Double, changedAt: Date, at date: Date, reduceMotion: Bool
    ) -> Double {
        let target = target(of: phase, at: date, reduceMotion: reduceMotion)
        let eased = max(0, min(1, date.timeIntervalSince(changedAt) / easeDuration(to: phase)))
        // Ease out: fast at first, settling onto the target.
        let blend = 1 - pow(1 - eased, 3)
        return from + (target - from) * blend
    }

    /// Where the bar is heading at `date` for a phase, before easing.
    static func target(of phase: ListenDisplay.Phase, at date: Date, reduceMotion: Bool) -> Double {
        switch phase {
        case .loading(let progress):
            let step = progress.step
            guard !reduceMotion else { return step.startFraction }
            let elapsed = max(0, date.timeIntervalSince(progress.since))
            let gap = step.milestone - step.startFraction
            let creep = gap * creepShare * (1 - exp(-elapsed / step.expectedDuration))
            let stallStart = step.expectedDuration * PublishStep.stallFactor
            var pulse = 0.0
            if elapsed > stallStart {
                // 0 → 1 → 0 each period: the front edge grows, then shrinks back.
                let cycle = (elapsed - stallStart) / pulsePeriod
                pulse = pulseReach * (0.5 - 0.5 * cos(2 * .pi * cycle))
            }
            return min(0.98, step.startFraction + creep + pulse)
        case .finished:
            return 1
        case .ready, .visit, .update, .checking, .problem:
            return 0
        }
    }
}
