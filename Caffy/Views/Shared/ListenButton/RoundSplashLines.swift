import SwiftUI

/// `SplashLines` for a round button: a ring of short ink lines shoots out
/// from around the circle when it's pressed, and each line shrinks to a dot.
///
/// It moves like the listen button's splash (same dash, timing and stroke),
/// but the lines are spaced evenly around the circle instead of fitted to a
/// wide capsule. They start one after another clockwise from the left, so the
/// burst still sweeps left → right. Reduce Motion turns it off.
///
/// Put it in an overlay centred on the circle; it reaches past its frame.
struct RoundSplashLines: View {
    let color: Color
    /// The circle's radius: the lines start just outside it.
    let radius: CGFloat
    /// Each change plays one burst.
    let trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burstStart: Date?

    private static let lineCount = 10
    /// The gap between the circle's edge and where each line starts.
    private static let gap: CGFloat = 5
    /// How far the lines travel: long and short in turn.
    private static let reaches: [CGFloat] = [18, 13]
    /// How far each line bows sideways, as a share of its length.
    private static let curl: CGFloat = 0.28
    /// Room for the lines past the view's own frame.
    private static let overhang: CGFloat = 40
    private static let lineDuration = 0.5
    private static let stagger = 0.015
    private static var totalDuration: Double { lineDuration + stagger * Double(lineCount - 1) }

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(paused: burstStart == nil)) { timeline in
                Canvas { context, size in
                    guard let burstStart else { return }
                    let elapsed = timeline.date.timeIntervalSince(burstStart)
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    for order in 0..<Self.lineCount {
                        let progress = (elapsed - Double(order) * Self.stagger) / Self.lineDuration
                        guard progress > 0, progress < 1 else { continue }
                        // The dash's head runs out along the line while its
                        // length shrinks from most of the line to a dot.
                        let eased = 1 - pow(1 - progress, 2)
                        let length = 0.6 * (1 - progress) + 0.03
                        let path = Self.line(order, around: center, radius: radius)
                            .trimmedPath(from: max(0, eased - length), to: eased)
                        let opacity = order.isMultiple(of: 2) ? 1 : 0.3
                        context.stroke(
                            path,
                            with: .color(color.opacity(opacity * (1 - progress * 0.4))),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                        )
                    }
                }
                .padding(-Self.overhang)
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

    /// Line `order`, counted clockwise from the left. Each bows a little to
    /// one side, alternating, like the listen button's S-shaped lines.
    private static func line(_ order: Int, around center: CGPoint, radius: CGFloat) -> Path {
        // On screen y points down, so a growing angle turns clockwise.
        let angle = Double.pi + Double(order) * 2 * .pi / Double(lineCount)
        let out = CGVector(dx: cos(angle), dy: sin(angle))
        let side = CGVector(dx: -out.dy, dy: out.dx)
        let reach = reaches[order % reaches.count]
        let bow = (order.isMultiple(of: 2) ? 1 : -1) * curl * reach

        let startDistance = radius + gap
        let start = CGPoint(x: center.x + out.dx * startDistance, y: center.y + out.dy * startDistance)
        let end = CGPoint(x: start.x + out.dx * reach, y: start.y + out.dy * reach)
        let control = CGPoint(
            x: (start.x + end.x) / 2 + side.dx * bow,
            y: (start.y + end.y) / 2 + side.dy * bow
        )
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        return path
    }
}
