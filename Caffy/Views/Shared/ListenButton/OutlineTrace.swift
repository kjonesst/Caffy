import SwiftUI

/// A short stroke that runs around the listen button's edge, starting at its
/// left and going clockwise, so it crosses the top left → right.
///
/// It runs one lap when a playlist is ready (`lapsAt`), and keeps lapping
/// slowly while the button announces new songs (`loops`). Reduce Motion
/// turns it off.
///
/// It stops while it can't be seen. Home lays out every era's card at once, so
/// the outlines of cards far down the page would otherwise keep being redrawn
/// on every frame. Where the stroke is depends only on the time, so it's in
/// the right place when it comes back.
struct OutlineTrace: View {
    let isCapsule: Bool
    let color: Color
    /// Keeps lapping, for the update state.
    let loops: Bool
    /// Each change runs one lap.
    let lapTrigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lapStart: Date?
    /// Scrolled to within `margin` of the screen.
    @State private var isInView = false
    /// Its screen is showing, rather than behind another tab.
    @State private var hasAppeared = false

    /// The stroke's length, as a share of the edge.
    private static let dashLength = 0.22
    private static let lineWidth = 2.0
    private static let lapDuration = 0.9
    private static let fadeDuration = 0.2
    private static let loopDuration = 2.4
    /// How close to the screen it starts moving, in screen heights: a little
    /// early, so it never starts in view.
    private static let margin = 0.1

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(paused: isPaused)) { timeline in
                let (head, opacity) = position(at: timeline.date)
                ZStack {
                    ButtonOutline(isCapsule: isCapsule)
                        .trim(from: max(0, head - Self.dashLength), to: min(1, max(0, head)))
                        .stroke(color, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                    // Where the stroke wraps past the start, its tail is drawn
                    // at the end of the edge.
                    if head < Self.dashLength {
                        ButtonOutline(isCapsule: isCapsule)
                            .trim(from: 1 - (Self.dashLength - max(0, head)), to: 1)
                            .stroke(color, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                            .opacity(loops ? 1 : 0)
                    }
                }
                .opacity(opacity)
            }
            .onGeometryChange(for: Bool.self) { proxy in
                PhotosNearScreen.isNear(size: proxy.size, visible: proxy.bounds(of: .scrollView), margin: Self.margin)
            } action: { inView in
                isInView = inView
            }
            .onAppear { hasAppeared = true }
            .onDisappear { hasAppeared = false }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: lapTrigger) {
                lapStart = .now
            }
            .task(id: lapStart) {
                guard lapStart != nil else { return }
                try? await Task.sleep(for: .seconds(Self.lapDuration + Self.fadeDuration))
                if !Task.isCancelled { lapStart = nil }
            }
        }
    }

    private var isPaused: Bool {
        !isInView || !hasAppeared || (!loops && lapStart == nil)
    }

    /// The stroke's head along the edge (0 to 1 + its length), and how
    /// visible it is.
    private func position(at date: Date) -> (head: Double, opacity: Double) {
        if let lapStart {
            let elapsed = date.timeIntervalSince(lapStart)
            let head = min(1, elapsed / Self.lapDuration) * (1 + Self.dashLength)
            let fade = elapsed > Self.lapDuration ? 1 - min(1, (elapsed - Self.lapDuration) / Self.fadeDuration) : 1
            return (head, fade)
        }
        if loops {
            let cycle = date.timeIntervalSinceReferenceDate / Self.loopDuration
            return (cycle - cycle.rounded(.down), 1)
        }
        return (0, 0)
    }
}

/// The button's edge as one path that starts at the middle of its left side
/// and runs clockwise: up, across the top left → right, down, and back.
struct ButtonOutline: Shape {
    let isCapsule: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midY = rect.midY
        guard isCapsule else {
            path.move(to: CGPoint(x: rect.minX, y: midY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
            return path
        }
        let radius = rect.height / 2
        let left = CGPoint(x: rect.minX + radius, y: midY)
        let right = CGPoint(x: rect.maxX - radius, y: midY)
        // Angles grow clockwise on screen, where y points down.
        path.move(to: CGPoint(x: rect.minX, y: midY))
        path.addArc(center: left, radius: radius, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.addLine(to: CGPoint(x: right.x, y: rect.minY))
        path.addArc(center: right, radius: radius, startAngle: .degrees(270), endAngle: .degrees(450), clockwise: false)
        path.addLine(to: CGPoint(x: left.x, y: rect.maxY))
        path.addArc(center: left, radius: radius, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.closeSubpath()
        return path
    }
}
