import SwiftUI

/// The burst of short lines around the listen button when it's pressed,
/// ported from the 3D button's `.splash` SVG and its `splash` keyframe.
///
/// Each line shoots outward from near the button's edge and shrinks to
/// nothing. The lines start one after another from the leftmost, so the
/// burst sweeps left → right. Reduce Motion turns it off.
struct SplashLines: View {
    let color: Color
    /// Each change plays one burst.
    let trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burstStart: Date?

    /// How far past the button the lines reach, so the canvas can hold them.
    static let overhang = CGSize(width: 64, height: 44)
    private static let lineDuration = 0.5
    private static let stagger = 0.015
    private static var totalDuration: Double { lineDuration + stagger * Double(SplashStroke.all.count - 1) }

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(paused: burstStart == nil)) { timeline in
                Canvas { context, size in
                    guard let burstStart else { return }
                    let elapsed = timeline.date.timeIntervalSince(burstStart)
                    let button = CGRect(
                        x: Self.overhang.width, y: Self.overhang.height,
                        width: size.width - Self.overhang.width * 2, height: size.height - Self.overhang.height * 2
                    )
                    for (order, stroke) in SplashStroke.leftToRight.enumerated() {
                        let progress = (elapsed - Double(order) * Self.stagger) / Self.lineDuration
                        guard progress > 0, progress < 1 else { continue }
                        // The dash's head runs out along the line while its
                        // length shrinks from most of the line to a dot.
                        let eased = 1 - pow(1 - progress, 2)
                        let length = 0.6 * (1 - progress) + 0.03
                        let path = stroke.path(around: button)
                            .trimmedPath(from: max(0, eased - length), to: eased)
                        context.stroke(
                            path,
                            with: .color(color.opacity(stroke.opacity * (1 - progress * 0.4))),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                        )
                    }
                }
                .padding(.horizontal, -Self.overhang.width)
                .padding(.vertical, -Self.overhang.height)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: trigger) {
                burstStart = .now
            }
            .task(id: burstStart) {
                guard burstStart != nil else { return }
                try? await Task.sleep(for: .seconds(Self.totalDuration))
                if !Task.isCancelled { burstStart = nil }
            }
        }
    }
}

/// One line of the splash, in the SVG's 342 × 208 space, where the button
/// sits in the middle at 60.5…281.5 across and 83…125 down.
///
/// Each SVG path is two curves: start → (start, a) → b, then b → (c, end) → end.
private struct SplashStroke {
    let start: CGPoint
    let a: CGPoint
    let b: CGPoint
    let c: CGPoint
    let end: CGPoint
    let opacity: Double

    private static let buttonInSVG = CGRect(x: 60.5, y: 83, width: 221, height: 42)

    static let all: [SplashStroke] = [
        .init(54.1054, 99.7837, 40.0984, 90.7874, 26.6893, 97.6362, 13.2802, 104.485, 1.5, 97.6362, 1),
        .init(285.273, 99.7841, 299.28, 90.7879, 312.689, 97.6367, 326.098, 104.486, 340.105, 95.4893, 1),
        .init(281.133, 64.9917, 287.96, 49.8089, 302.934, 48.2295, 317.908, 46.6501, 319.712, 36.5272, 0.3),
        .init(281.133, 138.984, 287.96, 154.167, 302.934, 155.746, 317.908, 157.326, 319.712, 167.449, 0.3),
        .init(230.578, 57.4476, 225.785, 41.5051, 236.061, 30.4998, 246.337, 19.4945, 244.686, 12.9998, 1),
        .init(230.578, 150.528, 225.785, 166.471, 236.061, 177.476, 246.337, 188.481, 244.686, 194.976, 1),
        .init(170.392, 57.0278, 173.89, 42.1322, 169.571, 29.54, 165.252, 16.9478, 168.751, 2.05227, 0.3),
        .init(170.392, 150.948, 173.89, 165.844, 169.571, 178.436, 165.252, 191.028, 168.751, 205.924, 0.3),
        .init(112.609, 57.4476, 117.401, 41.5051, 107.125, 30.4998, 96.8492, 19.4945, 98.5, 12.9998, 1),
        .init(112.609, 150.528, 117.401, 166.471, 107.125, 177.476, 96.8492, 188.481, 98.5, 194.976, 1),
        .init(62.2941, 64.9917, 55.4671, 49.8089, 40.4932, 48.2295, 25.5194, 46.6501, 23.7159, 36.5272, 0.3),
        .init(62.2941, 145.984, 55.4671, 161.167, 40.4932, 162.746, 25.5194, 164.326, 23.7159, 174.449, 0.3)
    ]

    /// In the order they start: by where they begin, left to right.
    static let leftToRight = all.sorted { $0.start.x < $1.start.x }

    private init(
        _ sx: Double, _ sy: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double,
        _ cx: Double, _ cy: Double, _ ex: Double, _ ey: Double, _ opacity: Double
    ) {
        start = CGPoint(x: sx, y: sy)
        a = CGPoint(x: ax, y: ay)
        b = CGPoint(x: bx, y: by)
        c = CGPoint(x: cx, y: cy)
        end = CGPoint(x: ex, y: ey)
        self.opacity = opacity
    }

    /// The line around a real button. Its start keeps the same place
    /// relative to the button's edges; the line's own shape is scaled
    /// evenly, so it isn't stretched on a wide or tall button.
    func path(around button: CGRect) -> Path {
        let svg = Self.buttonInSVG
        let scale = min(max(button.height / svg.height, 0.9), 1.3)
        // Across: in proportion to the button's width. Down: the same
        // distance from the nearest edge, scaled; or in proportion, beside it.
        let x = button.minX + (start.x - svg.minX) / svg.width * button.width
        let y: Double = if start.y < svg.minY {
            button.minY + (start.y - svg.minY) * scale
        } else if start.y > svg.maxY {
            button.maxY + (start.y - svg.maxY) * scale
        } else {
            button.minY + (start.y - svg.minY) / svg.height * button.height
        }
        let origin = CGPoint(x: x, y: y)
        func place(_ point: CGPoint) -> CGPoint {
            CGPoint(x: origin.x + (point.x - start.x) * scale, y: origin.y + (point.y - start.y) * scale)
        }
        var path = Path()
        path.move(to: origin)
        path.addCurve(to: place(b), control1: origin, control2: place(a))
        path.addCurve(to: place(end), control1: place(c), control2: place(end))
        return path
    }
}
