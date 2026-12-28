import SwiftUI

/// The pieces the drawn scenes are built from: the landing page's drawings, cut
/// into layers by `tools/onboarding-scenes` and moved here, a port of the
/// page's `SceneLayers.tsx`. Every position comes from the time, and with
/// Reduce Motion there's no time, so each layer sits where it was drawn.

/// The backgrounds the app draws itself. The rest of the scenes' colours are
/// in the artwork.
struct SceneColors {
    let sunsetSky: Color
    let roadSky: Color
    let crowdWall: Color
    let printsWall: Color
    /// What the crowd's back rows stand behind.
    let ledge: Color

    static func colors(for scheme: ColorScheme) -> SceneColors { scheme == .dark ? night : day }

    private static let day = SceneColors(
        sunsetSky: Theme.sunsetMustard,
        roadSky: Theme.sleeveTeal,
        crowdWall: Theme.sleeveTeal,
        printsWall: Theme.sunsetMustard,
        ledge: Theme.sunsetMustard
    )
    private static let night = SceneColors(
        sunsetSky: Color(hex: 0x1F2B42),
        roadSky: Color(hex: 0x24344D),
        crowdWall: Color(hex: 0x2A5A52),
        printsWall: Color(hex: 0x24344D),
        ledge: Color(hex: 0x8F6A2C)
    )
}

/// The time, for anything that loops. `nil` seconds stands still.
struct SceneClock {
    let seconds: Double?

    /// How far through a repeating loop it is, 0 to 1. `nil` when still.
    func loop(_ period: Double, offset: Double = 0) -> Double? {
        guard let seconds else { return nil }
        let turns = (seconds + offset) / period
        return turns - turns.rounded(.down)
    }

    /// -1 to 1 and back, easing at both ends. `period` is one way. 0 when still.
    func sway(_ period: Double, offset: Double = 0) -> Double {
        loop(period * 2, offset: offset).map { -cos($0 * 2 * .pi) } ?? 0
    }
}

/// The part of the stage that shows, in points.
///
/// The stage gets shorter when a step's text grows (a permission answer), so
/// everything stands on `floor`, which never moves within the scene. The whole
/// scene then slides with its bottom edge instead of rearranging itself.
struct SceneStageSize {
    let width: Double
    let height: Double
    /// The bottom edge. Well below the top, so tall scenes have room.
    var floor: Double { Self.canvasHeight }

    static let canvasHeight = 2000.0
}

/// Turns a drawing's own units into points on the stage.
struct SceneSpace {
    let scale: Double
    /// The drawing's top left corner on the stage.
    let origin: CGPoint
    /// How wide the drawing is, in its own units.
    let width: Double
    /// Whether the stage shows past the drawing's sides (see `land`).
    let isWide: Bool

    /// Stands the frame on the stage's bottom edge, as wide as the stage or
    /// wider, with `focus` (a place across the drawing) at `anchor` (0 to 1
    /// across the stage), or as near as keeps the drawing's sides out of view.
    /// On a tall stage it grows only to `maxScale`; the sky fills the rest.
    ///
    /// On a wide, short stage (an open iPhone Duo) filling the width would cut
    /// off the top, so it grows only until its lowest `keeping` units fill the
    /// height, and `land` carries on past its sides.
    init(
        frame: CGSize, in size: SceneStageSize, focus: Double, at anchor: Double = 0.5,
        keeping: Double, maxScale: Double = 0.46
    ) {
        scale = max(
            min(size.width / frame.width, size.height / keeping),
            min(maxScale, size.height / frame.height)
        )
        width = frame.width
        isWide = frame.width * scale < size.width - 0.5
        let x = size.width * anchor - focus * scale
        origin = CGPoint(
            x: isWide ? x : min(0, max(size.width - frame.width * scale, x)),
            y: size.floor - frame.height * scale
        )
    }

    /// One layer, where it was drawn. `x` and `y` move it in the drawing's units.
    func layer(
        _ name: String, _ box: CGRect, x: Double = 0, y: Double = 0,
        scale stretch: CGSize = CGSize(width: 1, height: 1), angle: Angle = .zero
    ) -> some View {
        Image(name)
            .resizable()
            .frame(width: box.width * scale, height: box.height * scale)
            .scaleEffect(stretch)
            .rotationEffect(angle)
            .position(x: origin.x + (box.midX + x) * scale, y: origin.y + (box.midY + y) * scale)
    }

    /// A layer as wide as the drawing. On a wide stage a mirrored copy stands
    /// at each side, so its lines run on from where they end.
    @ViewBuilder func land(_ name: String, _ box: CGRect) -> some View {
        if isWide {
            ForEach([-1.0, 1], id: \.self) { side in
                // A unit of overlap, so no seam shows.
                layer(name, box, x: side * (width - 1), scale: CGSize(width: -1, height: 1))
            }
        }
        layer(name, box)
    }

    /// A drawing that boils: its three frames shown in turn, 8 a second, so the
    /// lines shimmer like hand-drawn animation.
    func boil(_ name: String, _ box: CGRect, isLand: Bool = false, clock: SceneClock) -> some View {
        let shown = clock.loop(3.0 / 8).map { min(2, Int($0 * 3)) } ?? 0
        return ZStack {
            // All three stay loaded, so none blinks in late.
            ForEach(0..<3, id: \.self) { frame in
                Group {
                    if isLand {
                        self.land("\(name)\(frame)", box)
                    } else {
                        self.layer("\(name)\(frame)", box)
                    }
                }
                .opacity(frame == shown ? 1 : 0)
            }
        }
    }
}

/// The stage a scene plays on, with a clock that stops when nobody can see it.
/// The sky behind it is `OnboardingStage`'s, whose paper also hides whatever
/// hangs over the bottom edge.
struct SceneStage<Content: View>: View {
    @ViewBuilder let content: (SceneStageSize, SceneClock) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.caffySplashActive) private var splashActive

    var body: some View {
        GeometryReader { proxy in
            let size = SceneStageSize(width: proxy.size.width, height: proxy.size.height)
            TimelineView(.animation(paused: reduceMotion || scenePhase != .active || splashActive)) { timeline in
                let clock = SceneClock(seconds: reduceMotion ? nil : timeline.date.timeIntervalSinceReferenceDate)
                ZStack { content(size, clock) }
                    .frame(width: size.width, height: SceneStageSize.canvasHeight)
            }
            // Moves as one piece when the stage's height changes.
            .geometryGroup()
            .frame(width: size.width, height: size.height, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - People

/// The headphone people from the landing page's crowd (Open Peeps, by Pablo
/// Stanley, with headphones added), by their number in that set.
enum ScenePerson: Int {
    case mustardHeadphones = 13
    case holdingPhone = 78
    case shrugging = 68
    case tealHoodie = 8
    case braids = 31
    case redHeadphones = 37
    case hat = 17
    case buns = 66
    case gamer = 103
    case fringe = 87
    case silverHair = 101
    case oliveHeadphones = 27
    case topBun = 79
    case stripes = 4

    /// Width over height. The shrug is wider, to fit both hands.
    var aspectRatio: Double { self == .shrugging ? 336.0 / 282 : 1 }
}

/// Someone standing at the bottom of a scene, bobbing and leaning to their own
/// beat. They stand a little below the edge, so the cut-off waist never shows.
struct ScenePersonView: View {
    let person: ScenePerson
    let height: Double
    /// Where they stand across the stage.
    let x: Double
    let stage: SceneStageSize
    let clock: SceneClock
    /// Raises them off the bottom, for a back row.
    var lift = 0.0
    var facesLeft = false
    /// How long one bob takes, and where in it they start.
    var beat = 0.55
    var offset = 0.0
    /// Alone on stage people move less than in a crowd.
    var energy = 1.0

    private static let sink = 0.09

    var body: some View {
        let bob = (clock.sway(beat, offset: offset) + 1) / 2 * height * 0.03 * energy
        Image("Person\(person.rawValue)")
            .resizable()
            .frame(width: height * person.aspectRatio, height: height)
            .scaleEffect(x: facesLeft ? -1 : 1)
            .rotationEffect(.degrees(clock.sway(beat * 4, offset: offset * 1.7) * 2.6 * energy), anchor: .bottom)
            .position(x: x, y: stage.floor - height * (0.5 - Self.sink) - lift - bob)
    }
}
