import SwiftUI

/// A soft band of light that sweeps across a skeleton, so it reads as
/// waiting rather than broken. With Reduce Motion on, it gently fades in and
/// out instead.
///
/// Home and Library lay out a skeleton for every saved era, so each one only
/// animates while it's on screen. Only the band of light is redrawn each
/// frame, not the grey blocks under it.
struct SkeletonShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Whether a view around it found it on screen (see
    /// `shimmersOnlyOnScreen()`), for when it can't tell itself.
    @Environment(\.skeletonIsOnScreen) private var placedOnScreen

    /// How long one sweep, or one fade, takes.
    static let period = 1.6
    /// 30 frames a second: the sweep is slow and soft enough to look the
    /// same as at the full rate.
    private static let frameInterval = 1.0 / 30

    /// Some of it is on screen. `nil` when it can't tell from here, such as
    /// inside a `rotationEffect`.
    @State private var isInView: Bool?
    /// Its screen is showing, rather than behind another tab.
    @State private var hasAppeared = false

    private var schedule: AnimationTimelineSchedule {
        AnimationTimelineSchedule(minimumInterval: Self.frameInterval, paused: !(isInView ?? placedOnScreen) || !hasAppeared)
    }

    func body(content: Content) -> some View {
        Group {
            if reduceMotion {
                TimelineView(schedule) { context in
                    // 1 → 0.55 → 1 over one period.
                    content.opacity(0.775 + 0.225 * cos(Self.phase(at: context.date) * 2 * .pi))
                }
            } else {
                content.overlay {
                    TimelineView(schedule) { context in
                        let phase = Self.phase(at: context.date)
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
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
            }
        }
        // Only a change of the answer updates anything, so scrolling costs
        // no more than working it out.
        .onGeometryChange(for: Bool?.self) { proxy in
            Self.isOnScreen(proxy)
        } action: { inView in
            isInView = inView
        }
        .onAppear { hasAppeared = true }
        .onDisappear { hasAppeared = false }
    }

    /// Whether any of the view is on screen, or `nil` when it can't tell.
    fileprivate static func isOnScreen(_ proxy: GeometryProxy) -> Bool? {
        proxy.bounds(of: .scrollView).map {
            PhotosNearScreen.isNear(size: proxy.size, visible: $0, margin: 0)
        }
    }

    /// How far through a sweep it is at `date`, from 0 to 1. Read from the
    /// clock, so a skeleton that starts moving again picks up in step.
    private static func phase(at date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
    }
}

extension EnvironmentValues {
    /// Whether the skeletons here are on screen, as a view around them
    /// measured it. Only used where they can't tell themselves.
    @Entry var skeletonIsOnScreen = true
}

extension View {
    func skeletonShimmer() -> some View {
        modifier(SkeletonShimmer())
    }

    /// Tells the shimmering skeletons inside whether this view is on screen.
    /// For skeletons that can't tell themselves, such as tilted ones: put it
    /// outside the `rotationEffect`.
    func shimmersOnlyOnScreen() -> some View {
        modifier(ShimmersOnlyOnScreen())
    }
}

private struct ShimmersOnlyOnScreen: ViewModifier {
    @State private var isOnScreen = false

    func body(content: Content) -> some View {
        content
            .environment(\.skeletonIsOnScreen, isOnScreen)
            .onGeometryChange(for: Bool.self) { proxy in
                SkeletonShimmer.isOnScreen(proxy) ?? true
            } action: { onScreen in
                isOnScreen = onScreen
            }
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
