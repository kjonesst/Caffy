import SwiftUI

/// The landing page's mountain road, for the Privacy step, seen as if from a
/// car: the road's centre marks come over the crest and towards you, and the
/// mountains, the road's edges and the plants boil.
struct RoadScene: View {
    private static let frame = CGSize(width: 1440, height: 760)

    var body: some View {
        SceneStage { size, clock in
            let space = SceneSpace(frame: Self.frame, in: size, focus: 728, at: 0.56, keeping: 580)
            space.boil("RoadMountains", CGRect(x: 0, y: 224, width: 1440, height: 376), isLand: true, clock: clock)
            space.land("RoadGround", CGRect(x: 0, y: 460, width: 1440, height: 300))
            space.boil("RoadLane", CGRect(x: 500, y: 520, width: 440, height: 240), clock: clock)
            ZStack {
                // Two marks on one loop, half of it apart.
                ForEach(0..<2, id: \.self) { mark in
                    let place = RoadMark.place(at: clock.loop(3, offset: Double(mark) * 1.5), still: mark)
                    space.layer(
                        "RoadMark", CGRect(x: 714, y: 546, width: 28, height: 40), x: place.x, y: place.y,
                        scale: CGSize(width: place.scale, height: place.scale)
                    )
                    .opacity(place.opacity)
                }
            }
            .clipShape(RoadShape(space: space))
            space.boil("RoadPlantLeft", CGRect(x: 200, y: 434, width: 106, height: 116), clock: clock)
            space.boil("RoadPlantRight", CGRect(x: 1092, y: 390, width: 128, height: 140), clock: clock)

            ScenePersonView(
                person: .mustardHeadphones, height: min(size.width * 0.56, size.height * 0.57, 250), x: size.width * 0.24,
                stage: size, clock: clock, beat: 0.8, energy: 0.6
            )
        }
    }
}

/// The road, as a clip for its centre marks, so a mark comes up over the crest
/// and never shows off the road.
private struct RoadShape: Shape {
    let space: SceneSpace

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([(700, 534), (760, 537), (920, 800), (520, 800)].map { x, y in
            CGPoint(x: space.origin.x + x * space.scale, y: space.origin.y + y * space.scale)
        })
        path.closeSubpath()
        return path
    }
}

/// Where a centre mark is as it nears: small and slow by the crest, then
/// rushing past, on a curve sampled from real perspective.
private struct RoadMark {
    var x: Double
    var y: Double
    var scale: Double
    var opacity: Double

    /// The two marks as drawn, for when nothing moves.
    private static let drawn = [
        RoadMark(x: 0, y: 0, scale: 1, opacity: 1), RoadMark(x: -1, y: 48, scale: 1.17, opacity: 1),
    ]

    /// Offsets from the mark's drawn place, in the drawing's units.
    private static let stops: [(at: Double, mark: RoadMark)] = [
        (0, RoadMark(x: 1.4, y: -31, scale: 0.597, opacity: 0)),
        (0.08, RoadMark(x: 1.3, y: -27.6, scale: 0.642, opacity: 1)),
        (0.2, RoadMark(x: 1, y: -21.4, scale: 0.722, opacity: 1)),
        (0.3, RoadMark(x: 0.8, y: -14.9, scale: 0.807, opacity: 1)),
        (0.4, RoadMark(x: 0.5, y: -6.7, scale: 0.914, opacity: 1)),
        (0.5, RoadMark(x: 0.1, y: 4.1, scale: 1.053, opacity: 1)),
        (0.6, RoadMark(x: -0.4, y: 18.6, scale: 1.242, opacity: 1)),
        (0.7, RoadMark(x: -1.1, y: 39.6, scale: 1.515, opacity: 1)),
        (0.8, RoadMark(x: -2.3, y: 72.4, scale: 1.94, opacity: 1)),
        (0.9, RoadMark(x: -4.3, y: 130.8, scale: 2.698, opacity: 1)),
        (1, RoadMark(x: -9.1, y: 264, scale: 4.429, opacity: 1)),
    ]

    static func place(at progress: Double?, still index: Int) -> RoadMark {
        guard let progress else { return drawn[index] }
        guard let next = stops.firstIndex(where: { $0.at > progress }), next > 0 else { return stops[stops.count - 1].mark }
        let (from, to) = (stops[next - 1], stops[next])
        let share = (progress - from.at) / (to.at - from.at)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * share }
        return RoadMark(
            x: mix(from.mark.x, to.mark.x), y: mix(from.mark.y, to.mark.y),
            scale: mix(from.mark.scale, to.mark.scale), opacity: mix(from.mark.opacity, to.mark.opacity)
        )
    }
}
