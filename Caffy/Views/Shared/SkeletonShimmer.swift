import SwiftUI

/// A soft band of light that sweeps across a skeleton, so it reads as
/// waiting rather than broken. With Reduce Motion on, it gently fades in and
/// out instead.
struct SkeletonShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long one sweep, or one fade, takes.
    static let period = 1.6

    func body(content: Content) -> some View {
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: Self.period) / Self.period
            if reduceMotion {
                // 1 → 0.55 → 1 over one period.
                content.opacity(0.775 + 0.225 * cos(phase * 2 * .pi))
            } else {
                content.overlay {
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        LinearGradient(
                            colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: width * 0.6)
                        // From fully off the left edge to fully off the right.
                        .offset(x: -width * 0.6 + phase * width * 1.6)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
            }
        }
    }
}

extension View {
    func skeletonShimmer() -> some View {
        modifier(SkeletonShimmer())
    }
}

/// One grey block of a skeleton, standing in for a line of text or a photo.
struct SkeletonBlock: View {
    var width: CGFloat?
    var height: CGFloat
    var radius: CGFloat = 4

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Theme.hairline)
            .frame(width: width, height: height)
    }
}
