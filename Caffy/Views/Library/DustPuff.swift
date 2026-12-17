import SwiftUI

/// The puff of dust that billows out from under a thrown era card as it
/// lands, as if it dropped onto the page. Drawn behind the card, so the
/// puffs spill out past its edges, and thinned away within `duration`.
///
/// Plays once from `start`; `nil` draws nothing. Reduce Motion turns it off.
struct DustPuff: View {
    let start: Date?
    /// Pale warm taupe: dust, light against both the cream pages and the
    /// river's colours.
    var color = Color(hex: 0xC9B8A3)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long the dust takes to clear, from landing.
    static let duration = 0.8
    /// How far past the card the puffs can reach, so the canvas can hold them.
    private static let overhang: CGFloat = 80
    /// How much each puff swells as it drifts out.
    private static let growth = 2.2
    /// How far every puff rises as it drifts, like dust lifting off the page.
    private static let rise = 12.0
    private static let peakOpacity = 0.55

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(paused: start == nil)) { timeline in
                Canvas { context, size in
                    guard let start else { return }
                    let elapsed = timeline.date.timeIntervalSince(start)
                    guard elapsed < Self.duration else { return }
                    let card = CGRect(origin: .zero, size: size).insetBy(dx: Self.overhang, dy: Self.overhang)
                    // One blur over the whole layer, so the puffs merge into smoke.
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: 12))
                        for puff in Self.puffs {
                            let progress = (elapsed - puff.delay) / puff.lifetime
                            guard progress > 0, progress < 1 else { continue }
                            draw(puff, at: progress, around: card, in: &layer)
                        }
                    }
                }
                .padding(-Self.overhang)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func draw(_ puff: Puff, at progress: Double, around card: CGRect, in layer: inout GraphicsContext) {
        let eased = 1 - pow(1 - progress, 3)
        let (edgePoint, normal, tangent) = puff.edge.place(puff.along, on: card)
        // Starts just under the card's edge, then drifts out, spreading away
        // from the middle of its edge and lifting a little.
        let spread = (puff.along - 0.5) * puff.distance * 0.6
        let out = -puff.radius * 0.5 + puff.distance * eased
        let centre = CGPoint(
            x: edgePoint.x + normal.dx * out + tangent.dx * spread * eased,
            y: edgePoint.y + normal.dy * out + tangent.dy * spread * eased - Self.rise * eased
        )
        let radius = puff.radius * (1 + (Self.growth - 1) * eased)
        // Thickens fast as it's knocked up, then thins slowly away.
        let opacity = progress < 0.15 ? progress / 0.15 : pow(1 - (progress - 0.15) / 0.85, 1.5)
        layer.fill(
            Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)),
            with: .color(color.opacity(Self.peakOpacity * opacity))
        )
    }
}

extension DustPuff {
    /// One puff: where it leaves the card, and how it drifts.
    struct Puff {
        enum Edge: CaseIterable {
            case bottom, top, left, right

            /// The point `along` (0–1) this edge of `card`, the way out of
            /// the card there, and the way along the edge.
            func place(_ along: Double, on card: CGRect) -> (CGPoint, CGVector, CGVector) {
                switch self {
                case .bottom: (CGPoint(x: card.minX + card.width * along, y: card.maxY), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0))
                case .top: (CGPoint(x: card.minX + card.width * along, y: card.minY), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0))
                case .left: (CGPoint(x: card.minX, y: card.minY + card.height * along), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1))
                case .right: (CGPoint(x: card.maxX, y: card.minY + card.height * along), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1))
                }
            }
        }

        let edge: Edge
        /// Where along its edge it starts, 0–1.
        let along: Double
        let radius: Double
        /// How far out from the edge it drifts.
        let distance: Double
        let delay: Double
        let lifetime: Double
    }

    /// The puffs of every landing, the same each time. Most come from the
    /// bottom edge, which the card lands on.
    static let puffs: [Puff] = {
        var random = SeededRandom(seed: 0xD057)
        let counts: [(Puff.Edge, Int)] = [(.bottom, 18), (.top, 10), (.left, 8), (.right, 8)]
        return counts.flatMap { edge, count in
            (0..<count).map { index in
                // Evenly spaced along the edge, nudged so it doesn't look ruled.
                let slot = (Double(index) + 0.5) / Double(count)
                let along = min(1, max(0, slot + random.next(in: -0.4...0.4) / Double(count)))
                let delay = random.next(in: 0...0.12)
                return Puff(
                    edge: edge,
                    along: along,
                    radius: random.next(in: 12...22),
                    distance: random.next(in: 25...60),
                    delay: delay,
                    lifetime: min(duration - delay, random.next(in: 0.55...0.8))
                )
            }
        }
    }()
}

/// A small repeatable random generator (SplitMix64), so the dust looks
/// scattered but is the same on every landing.
private struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        let unit = Double(z >> 11) / Double(1 << 53)
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }
}
