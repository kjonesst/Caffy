import SwiftUI

/// The landing page's hero, for the Photos step: the sun and its outline turn
/// opposite ways, the sea runs left to right without end, its reflections
/// ripple and the birds tilt. Someone on the beach looks up from their phone.
/// The sun rises over the sea when the step opens.
///
/// In dark mode the sun is a full moon, and there are stars (`NightSky`) in
/// place of the birds.
struct SunsetScene: View {
    var arrival = OnboardingScene.Arrival.opening

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasRisen = false

    private static let frame = CGSize(width: 1440, height: 860)

    var body: some View {
        SceneStage { size, clock in
            let space = SceneSpace(frame: Self.frame, in: size, focus: 1052, at: 0.6, keeping: 640)
            let isNight = colorScheme == .dark
            // The moon only rocks, so its craters stay the right way up and
            // out of the sea.
            let turn = isNight ? clock.sway(8) * 3 : (clock.loop(90) ?? 0) * 360
            Group {
                space.layer("SunsetSun", CGRect(x: 706, y: 344, width: 692, height: 692), angle: .degrees(turn))
                space.layer("SunsetSunRing", CGRect(x: 696, y: 338, width: 692, height: 692), angle: .degrees((clock.loop(70) ?? 0) * -360))
            }
            // From below the sea, which starts this far under the sun's top.
            .offset(y: isUp ? 0 : 380 * space.scale)
            .animation(sunrise, value: isUp)
            if !isNight {
                space.layer("SunsetBird1", CGRect(x: 744, y: 278, width: 84, height: 36), angle: .degrees(clock.sway(2.8) * 5.5))
                space.layer("SunsetBird2", CGRect(x: 804, y: 230, width: 72, height: 34), angle: .degrees(clock.sway(3.6, offset: 1.3) * -5.5))
            }

            // Copies of the sea side by side; sliding them one width and
            // starting again looks like one endless band.
            let slide = (clock.loop(40) ?? 0) * Self.frame.width
            ForEach(space.isWide ? -1..<3 : 0..<2, id: \.self) { copy in
                space.layer("SunsetSea", CGRect(x: 0, y: 706, width: 1440, height: 154), x: slide - Double(copy) * Self.frame.width)
            }
            Group {
                glint("SunsetGlint1", CGRect(x: 800, y: 734, width: 460, height: 32), sway: clock.sway(3.4), in: space)
                glint("SunsetGlint2", CGRect(x: 860, y: 760, width: 340, height: 32), sway: -clock.sway(4.2, offset: 2.1), in: space)
            }
            .opacity(isUp ? 1 : 0)
            .animation(sunrise, value: isUp)
            space.land("SunsetSand", CGRect(x: 0, y: 768, width: 1440, height: 92))

            ScenePersonView(
                person: .holdingPhone, height: min(size.width * 0.56, size.height * 0.56, 250), x: size.width * 0.27,
                stage: size, clock: clock, beat: 0.9, energy: 0.5
            )
        }
        .onAppear { hasRisen = true }
    }

    private var isUp: Bool { hasRisen || reduceMotion }

    /// Once the beach is in place.
    private var sunrise: Animation {
        .smooth(duration: 0.9).delay(arrival == .swapped ? OnboardingStyle.sceneRiseDelay + 0.3 : 0.2)
    }

    private func glint(_ name: String, _ box: CGRect, sway: Double, in space: SceneSpace) -> some View {
        space.layer(name, box, x: sway * 6, scale: CGSize(width: 1 + sway * 0.05, height: 1))
            .opacity(0.925 + sway * 0.075)
    }
}
