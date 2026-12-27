import SwiftUI

/// The landing page's crowd, for the Apple Music step: rows of people with
/// headphones on, walking past each other the way they face and bobbing like a
/// crowd at a gig. They pop up when the step opens, front row first. With
/// Reduce Motion they simply stand there.
///
/// A phone fits few people across, so unlike on the landing page a whole row
/// walks one way: nobody bunches up or leaves a gap. The back rows stand
/// behind ledges, which hide where the drawings end.
struct CrowdScene: View {
    var arrival = OnboardingScene.Arrival.opening

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasRisen = false

    private struct Row {
        let people: [ScenePerson]
        let scale: Double
        /// How far up the row stands, in front row people.
        let lift: Double
        /// Points a second; negative walks left.
        let walk: Double
        let delay: Double
    }

    /// Back to front.
    private static let rows = [
        Row(people: [.topBun, .mustardHeadphones, .stripes, .oliveHeadphones], scale: 0.84, lift: 0.7, walk: 6, delay: 0.36),
        Row(people: [.redHeadphones, .hat, .tealHoodie, .fringe], scale: 0.92, lift: 0.35, walk: -9, delay: 0.24),
        Row(people: [.braids, .gamer, .buns, .silverHair], scale: 1, lift: 0, walk: 12, delay: 0.12),
    ]

    var body: some View {
        let colors = SceneColors.colors(for: colorScheme)
        let line = OnboardingStyle.palette(for: colorScheme).line

        SceneStage { size, clock in
            let height = min(size.width * 0.46, 205)
            ForEach(Self.rows.indices, id: \.self) { index in
                row(index, height: height, size: size, clock: clock)
                if Self.rows[index].lift > 0 {
                    let ledge = Ledge(top: size.floor - height * Self.rows[index].lift, phase: Double(index) * 2)
                    ZStack {
                        ledge.fill(colors.ledge)
                        ledge.stroke(line, lineWidth: Theme.Stroke.bold)
                    }
                    // Up with the row in front of it.
                    .offset(y: isUp ? 0 : height * Self.rows[index].lift + Theme.Stroke.bold * 2 + dip)
                    .animation(.smooth(duration: 0.4).delay(entranceDelay), value: isUp)
                }
            }
        }
        .onAppear { hasRisen = true }
    }

    private var isUp: Bool { hasRisen || reduceMotion }

    /// How much further down everything starts when it takes over from another
    /// scene. The paper may still be that much lower than where it will stop,
    /// and nothing should show above it yet.
    private var dip: Double { arrival == .swapped ? 200 : 0 }

    /// Waits for the last scene to sink, or for the paper to start sliding.
    private var entranceDelay: Double {
        switch arrival {
        case .opening: 0
        case .uncovered: 0.12
        case .swapped: OnboardingStyle.sceneRiseDelay - 0.12
        }
    }

    private func row(_ index: Int, height: Double, size: SceneStageSize, clock: SceneClock) -> some View {
        let row = Self.rows[index]
        let personHeight = height * row.scale
        let track = size.width + personHeight
        let count = max(row.people.count, Int((track / (personHeight * 0.73)).rounded(.up)))

        return ForEach(0..<count, id: \.self) { place in
            // A little uneven, but the same every time.
            let unevenness = sin(Double(place * 7 + index * 3)) * 0.1
            let start = (Double(place) + 0.5 + unevenness) / Double(count) * track
            let walked = start + (clock.seconds ?? 0) * row.walk
            let x = walked - (walked / track).rounded(.down) * track - personHeight / 2

            ScenePersonView(
                person: row.people[place % row.people.count], height: personHeight, x: x,
                stage: size, clock: clock, lift: height * row.lift, facesLeft: row.walk < 0,
                beat: 0.44 + Double(place * 5 % 7) * 0.025, offset: Double(place) * 0.37 + Double(index) * 0.21
            )
            .offset(y: isUp ? 0 : personHeight + height * row.lift + dip)
            .animation(.spring(duration: 0.55, bounce: 0.3).delay(entranceDelay + row.delay + Double(place * 3 % 5) * 0.04), value: isUp)
        }
    }
}

/// A band across the stage with a hand-drawn top edge. It carries on below the
/// stage, so no sky shows under it while the paper is still sliding up.
private struct Ledge: Shape {
    let top: Double
    let phase: Double

    private static let overhang = 300.0

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: -6, y: rect.maxY + Self.overhang))
        for x in stride(from: -6, through: rect.width + 6, by: 6) {
            path.addLine(to: CGPoint(x: x, y: top + 1.6 * sin(x / 43 + phase) + 0.8 * sin(x / 17 + phase * 2)))
        }
        path.addLine(to: CGPoint(x: rect.width + 6, y: rect.maxY + Self.overhang))
        path.closeSubpath()
        return path
    }
}
