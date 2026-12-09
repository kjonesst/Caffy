import SwiftUI

/// The listen button's ↗, which dashes out to the right and comes back in
/// from the left as Apple Music opens, like the 3D button's `arrow` keyframe.
/// With Reduce Motion it fades out and back instead.
struct ArrowDash: View {
    let systemName: String
    let size: CGFloat
    /// Each change plays one dash.
    let trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Values {
        var x = 0.0
        var opacity = 1.0
    }

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: .bold))
            .contentTransition(.symbolEffect(.replace))
            .keyframeAnimator(initialValue: Values(), trigger: trigger) { arrow, values in
                arrow
                    .offset(x: values.x)
                    .opacity(values.opacity)
            } keyframes: { _ in
                let moves = !reduceMotion
                KeyframeTrack(\.x) {
                    if moves {
                        CubicKeyframe(60, duration: 0.22)
                        MoveKeyframe(-40)
                        SpringKeyframe(0, duration: 0.23, spring: .bouncy)
                    } else {
                        MoveKeyframe(0)
                    }
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0, duration: 0.22)
                    LinearKeyframe(1, duration: 0.23)
                }
            }
    }
}

/// The small dot that pulses beside the label while it announces new songs.
struct UpdateDot: View {
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .phaseAnimator(reduceMotion ? [false] : [false, true]) { dot, isPulsing in
                dot
                    .scaleEffect(isPulsing ? 1.35 : 1)
                    .opacity(isPulsing ? 0.6 : 1)
            } animation: { _ in
                .easeInOut(duration: 0.6)
            }
            .accessibilityHidden(true)
    }
}
