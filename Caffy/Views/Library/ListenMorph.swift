import SwiftUI

// The "tuck and pop" between an era card's two listen buttons.
//
// When the plain bar scrolls up to the card's top edge, it tucks: it narrows
// into a capsule and fades. Then the compact pill pops up over the edge with
// a jelly wobble. Scrolling back plays the same thing mirrored: the pill
// squashes and sinks, then the bar un-tucks with a wobble of its own.
//
// Each modifier draws its button at rest from `isPinned`, and a keyframe
// animator adds the motion on top as offsets that end at zero. So a button
// always settles in the right place, whatever the animator does once its
// keyframes run out. With Reduce Motion on, the offsets stay at zero and the
// buttons only crossfade.

/// Offsets from a button's resting look, animated by keyframes.
private struct MorphOffsets {
    var width = 0.0
    var height = 0.0
    var corner = 0.0
    var y = 0.0
    var opacity = 0.0
}

/// Timings shared by both halves, so the pop waits for the tuck and the
/// un-tuck waits for the sink.
private enum MorphTiming {
    /// How long the pill waits before popping, while the bar tucks.
    static let popDelay = 0.12
    /// How long the bar waits before un-tucking, while the pill sinks.
    static let untuckDelay = 0.2
    /// The crossfade used instead when Reduce Motion is on.
    static let reducedFade = Animation.easeInOut(duration: 0.2)
}

// MARK: - The plain bar

/// The plain listen bar's half: it tucks away as the card pins its pill, and
/// un-tucks when the pill goes.
struct RectTuck: ViewModifier {
    let isPinned: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The tucked bar: a little over half as wide, a capsule, and invisible.
    private static let tuckedWidth = 0.55
    private static let tuckedHeight = 0.85
    private static let tuckedCorner = 24.0

    private var restWidth: Double { isPinned && !reduceMotion ? Self.tuckedWidth : 1 }
    private var restHeight: Double { isPinned && !reduceMotion ? Self.tuckedHeight : 1 }
    private var restCorner: Double { isPinned && !reduceMotion ? Self.tuckedCorner : 0 }
    private var restOpacity: Double { isPinned ? 0 : 1 }

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: MorphOffsets(), trigger: isPinned) { content, offsets in
                content
                    .clipShape(TuckShape(
                        width: restWidth + offsets.width,
                        height: restHeight + offsets.height,
                        corner: restCorner + offsets.corner
                    ))
                    .opacity(restOpacity + offsets.opacity)
            } keyframes: { _ in
                let animates = !reduceMotion
                let tucking = isPinned
                KeyframeTrack(\.width) {
                    if !animates {
                        MoveKeyframe(0)
                    } else if tucking {
                        MoveKeyframe(1 - Self.tuckedWidth)
                        CubicKeyframe(0, duration: 0.18)
                    } else {
                        MoveKeyframe(Self.tuckedWidth - 1)
                        LinearKeyframe(Self.tuckedWidth - 1, duration: MorphTiming.untuckDelay)
                        CubicKeyframe(0.08, duration: 0.18)
                        CubicKeyframe(-0.03, duration: 0.12)
                        CubicKeyframe(0, duration: 0.1)
                    }
                }
                KeyframeTrack(\.height) {
                    if !animates {
                        MoveKeyframe(0)
                    } else if tucking {
                        MoveKeyframe(1 - Self.tuckedHeight)
                        CubicKeyframe(0, duration: 0.18)
                    } else {
                        MoveKeyframe(Self.tuckedHeight - 1)
                        LinearKeyframe(Self.tuckedHeight - 1, duration: MorphTiming.untuckDelay)
                        CubicKeyframe(0.04, duration: 0.18)
                        CubicKeyframe(-0.01, duration: 0.12)
                        CubicKeyframe(0, duration: 0.1)
                    }
                }
                KeyframeTrack(\.corner) {
                    if !animates {
                        MoveKeyframe(0)
                    } else if tucking {
                        MoveKeyframe(-Self.tuckedCorner)
                        CubicKeyframe(0, duration: 0.14)
                    } else {
                        MoveKeyframe(Self.tuckedCorner)
                        LinearKeyframe(Self.tuckedCorner, duration: MorphTiming.untuckDelay)
                        CubicKeyframe(0, duration: 0.16)
                    }
                }
                KeyframeTrack(\.opacity) {
                    if !animates {
                        MoveKeyframe(0)
                    } else if tucking {
                        MoveKeyframe(1)
                        LinearKeyframe(1, duration: 0.08)
                        LinearKeyframe(0, duration: 0.1)
                    } else {
                        MoveKeyframe(-1)
                        LinearKeyframe(-1, duration: MorphTiming.untuckDelay)
                        LinearKeyframe(0, duration: 0.1)
                    }
                }
            }
            .animation(reduceMotion ? MorphTiming.reducedFade : nil, value: isPinned)
            .allowsHitTesting(!isPinned)
            .accessibilityHidden(isPinned)
    }
}

/// A rounded rectangle a fraction of its frame's width and height, centred.
/// Narrowing it while rounding its corners squeezes the bar into a capsule
/// without stretching its corners the way a scale would.
private struct TuckShape: Shape {
    var width: Double
    var height: Double
    var corner: Double

    /// How far past its frame the bar may draw while it isn't tucking, so its
    /// press splash isn't cut off.
    private static let restingOverhang = 120.0

    func path(in rect: CGRect) -> Path {
        if width >= 1, height >= 1, corner <= 0 {
            return Path(rect.insetBy(dx: -Self.restingOverhang, dy: -Self.restingOverhang))
        }
        let size = CGSize(width: rect.width * max(width, 0), height: rect.height * max(height, 0))
        let frame = CGRect(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        let radius = min(max(corner, 0), min(size.width, size.height) / 2)
        return Path(roundedRect: frame, cornerRadius: radius, style: .continuous)
    }
}

// MARK: - The pinned pill

/// The compact pill's half: it pops up over the card's edge with a jelly
/// wobble as the bar tucks, and squashes and sinks as the bar comes back.
struct PillPop: ViewModifier {
    let isPinned: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The hidden pill: small, a little low (behind the card's edge), and invisible.
    private static let hiddenScale = 0.4
    private static let hiddenY = 14.0

    private var restScale: Double { isPinned || reduceMotion ? 1 : Self.hiddenScale }
    private var restY: Double { isPinned || reduceMotion ? 0 : Self.hiddenY }
    private var restOpacity: Double { isPinned ? 1 : 0 }

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: MorphOffsets(), trigger: isPinned) { content, offsets in
                content
                    .scaleEffect(
                        x: restScale + offsets.width,
                        y: restScale + offsets.height,
                        anchor: .bottom
                    )
                    .offset(y: restY + offsets.y)
                    .opacity(restOpacity + offsets.opacity)
            } keyframes: { _ in
                let animates = !reduceMotion
                let popping = isPinned
                let hidden = Self.hiddenScale
                // Pop: from small and low, stretch wide, then tall, then settle.
                // Sink: squash wide, stretch up, then shrink away behind the edge.
                KeyframeTrack(\.width) {
                    if !animates {
                        MoveKeyframe(0)
                    } else if popping {
                        MoveKeyframe(hidden - 1)
                        LinearKeyframe(hidden - 1, duration: MorphTiming.popDelay)
                        CubicKeyframe(0.15, duration: 0.16)
                        CubicKeyframe(-0.06, duration: 0.1)
                        CubicKeyframe(0.03, duration: 0.09)
                        CubicKeyframe(0, duration: 0.08)
                    } else {
                        MoveKeyframe(1 - hidden)
                        CubicKeyframe(1.1 - hidden, duration: 0.1)
                        CubicKeyframe(0.5 - hidden, duration: 0.2)
                        CubicKeyframe(0, duration: 0.1)
                    }
                }
                KeyframeTrack(\.height) {
                    if !animates {
                        MoveKeyframe(0)
                    } else if popping {
                        MoveKeyframe(hidden - 1)
                        LinearKeyframe(hidden - 1, duration: MorphTiming.popDelay)
                        CubicKeyframe(-0.15, duration: 0.14)
                        CubicKeyframe(0.1, duration: 0.12)
                        CubicKeyframe(-0.03, duration: 0.09)
                        CubicKeyframe(0, duration: 0.08)
                    } else {
                        MoveKeyframe(1 - hidden)
                        CubicKeyframe(0.88 - hidden, duration: 0.1)
                        CubicKeyframe(1.1 - hidden, duration: 0.1)
                        CubicKeyframe(0, duration: 0.2)
                    }
                }
                KeyframeTrack(\.y) {
                    if !animates {
                        MoveKeyframe(0)
                    } else if popping {
                        MoveKeyframe(Self.hiddenY)
                        LinearKeyframe(Self.hiddenY, duration: MorphTiming.popDelay)
                        CubicKeyframe(-6, duration: 0.18)
                        CubicKeyframe(0, duration: 0.15)
                    } else {
                        MoveKeyframe(-Self.hiddenY)
                        LinearKeyframe(-Self.hiddenY, duration: 0.12)
                        CubicKeyframe(0, duration: 0.2)
                    }
                }
                KeyframeTrack(\.opacity) {
                    if !animates {
                        MoveKeyframe(0)
                    } else if popping {
                        MoveKeyframe(-1)
                        LinearKeyframe(-1, duration: MorphTiming.popDelay)
                        LinearKeyframe(0, duration: 0.1)
                    } else {
                        MoveKeyframe(1)
                        LinearKeyframe(1, duration: 0.2)
                        LinearKeyframe(0, duration: 0.12)
                    }
                }
            }
            .animation(reduceMotion ? MorphTiming.reducedFade : nil, value: isPinned)
            .allowsHitTesting(isPinned)
            .accessibilityHidden(!isPinned)
    }
}
