import SwiftUI

/// The two birds over the beach, by day. They're part of the sky, like the
/// stars at night: when the beach sinks after the Photos step they stay, and
/// glide up to the top left corner for Notifications. With Reduce Motion they
/// hold still.
struct SkyBirds: View {
    /// Where they are on the screen, and how big: points for each of the
    /// beach drawing's units.
    struct Place: Equatable {
        let center: CGPoint
        let scale: Double
    }

    let place: Place

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.caffySplashActive) private var splashActive

    /// Where each was drawn over the beach, and the box round both.
    private static let first = CGRect(x: 744, y: 278, width: 84, height: 36)
    private static let second = CGRect(x: 804, y: 230, width: 72, height: 34)
    private static let box = first.union(second)

    /// Where they were drawn: over the beach, which fills `space`.
    static func overBeach(in space: CGRect) -> Place {
        let stage = SceneStageSize(width: space.width, height: space.height)
        let beach = SunsetScene.space(in: stage)
        return Place(
            center: CGPoint(
                x: space.minX + beach.origin.x + box.midX * beach.scale,
                // The beach stands on the bottom of its space.
                y: space.maxY - stage.floor + beach.origin.y + box.midY * beach.scale
            ),
            scale: beach.scale
        )
    }

    /// The top left corner, beside the Back button and over the title.
    static func inCorner(below safeAreaTop: Double) -> Place {
        Place(center: CGPoint(x: 112, y: safeAreaTop + 32), scale: 0.46)
    }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || scenePhase != .active || splashActive)) { timeline in
            let clock = SceneClock(seconds: reduceMotion ? nil : timeline.date.timeIntervalSinceReferenceDate)
            ZStack {
                bird("SunsetBird1", Self.first, tilt: clock.sway(2.8) * 5.5)
                bird("SunsetBird2", Self.second, tilt: clock.sway(3.6, offset: 1.3) * -5.5)
            }
        }
        .frame(width: Self.box.width, height: Self.box.height)
        .scaleEffect(place.scale)
        .position(place.center)
        .accessibilityHidden(true)
    }

    private func bird(_ name: String, _ frame: CGRect, tilt: Double) -> some View {
        Image(name)
            .resizable()
            .frame(width: frame.width, height: frame.height)
            .rotationEffect(.degrees(tilt))
            .position(x: frame.midX - Self.box.minX, y: frame.midY - Self.box.minY)
    }
}
