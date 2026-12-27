import SwiftUI

/// The stars in dark mode, behind the scenes that are out of doors: small dots
/// and a few four-pointed stars, each twinkling at its own pace. With Reduce
/// Motion they stand still.
struct NightSky: View {
    /// False stops the twinkling, for when the stars aren't showing.
    let isTwinkling: Bool

    /// The moon in the night artwork (`tools/onboarding-scenes`), for drawing
    /// one in the app.
    static let moon = Color(hex: 0xE6D8B4)
    static let crater = Color(hex: 0xCBB88C)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.caffySplashActive) private var splashActive

    var body: some View {
        GeometryReader { proxy in
            let stars = NightStar.field(in: proxy.size)
            // Slow enough that 15 frames a second looks smooth.
            TimelineView(.animation(
                minimumInterval: 1.0 / 15,
                paused: !isTwinkling || reduceMotion || scenePhase != .active || splashActive
            )) { timeline in
                let clock = SceneClock(seconds: reduceMotion ? nil : timeline.date.timeIntervalSinceReferenceDate)
                Canvas { context, _ in
                    for star in stars {
                        let glow = (clock.sway(star.period, offset: star.offset) + 1) / 2
                        context.opacity = 0.35 + 0.6 * glow
                        context.fill(star.path(scale: 0.8 + 0.3 * glow), with: .color(Theme.Night.ink))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One star, and where it is in the sky.
nonisolated struct NightStar: Equatable {
    let center: CGPoint
    let radius: Double
    /// Four-pointed; otherwise a dot.
    let hasPoints: Bool
    /// How long it takes to brighten, and where in that it starts.
    let period: Double
    let offset: Double

    /// About one star to a square this big, so a wider sky has more of them.
    private static let spacing = 50.0

    /// Fills the sky evenly but not in rows. The same size always gives the
    /// same stars.
    static func field(in size: CGSize) -> [NightStar] {
        let columns = Int((size.width / spacing).rounded(.up))
        let rows = Int((size.height / spacing).rounded(.up))
        guard columns > 0, rows > 0 else { return [] }

        return (0..<rows).flatMap { row in
            (0..<columns).compactMap { column in star(column: column, row: row, in: size) }
        }
    }

    private static func star(column: Int, row: Int, in size: CGSize) -> NightStar? {
        func chance(_ salt: Int) -> Double { noise(column, row, salt) }
        // A few gaps, as in a real sky.
        guard chance(0) > 0.22 else { return nil }
        let center = CGPoint(
            x: (Double(column) + 0.1 + 0.8 * chance(1)) * spacing,
            y: (Double(row) + 0.1 + 0.8 * chance(2)) * spacing
        )
        let hasPoints = chance(3) > 0.82
        let radius = hasPoints ? 4 + 2.5 * chance(4) : 0.9 + 1.1 * chance(4)
        guard center.x + radius < size.width, center.y + radius < size.height else { return nil }
        return NightStar(
            center: center, radius: radius, hasPoints: hasPoints,
            period: 1.4 + 2.2 * chance(5), offset: 8 * chance(6)
        )
    }

    func path(scale: Double) -> Path {
        let reach = radius * scale
        guard hasPoints else {
            return Path(ellipseIn: CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2))
        }
        // The sides are drawn in towards the middle.
        let waist = reach * 0.12
        var path = Path()
        path.move(to: CGPoint(x: center.x, y: center.y - reach))
        for (x, y) in [(1.0, 0.0), (0, 1), (-1, 0), (0, -1)] {
            // Between this point and the one before it, a quarter turn back.
            let (sideX, sideY) = (x + y, y - x)
            path.addQuadCurve(
                to: CGPoint(x: center.x + x * reach, y: center.y + y * reach),
                control: CGPoint(x: center.x + sideX * waist, y: center.y + sideY * waist)
            )
        }
        path.closeSubpath()
        return path
    }

    /// 0 to 1, scattered, but always the same for the same place.
    private static func noise(_ x: Int, _ y: Int, _ salt: Int) -> Double {
        var hash = UInt64(x) &* 73_856_093 ^ UInt64(y) &* 19_349_663 ^ UInt64(salt + 1) &* 83_492_791
        hash = (hash ^ (hash >> 30)) &* 0xBF58_476D_1CE4_E5B9
        hash = (hash ^ (hash >> 27)) &* 0x94D0_49BB_1331_11EB
        hash ^= hash >> 31
        return Double(hash % 10_000) / 10_000
    }
}

#Preview {
    NightSky(isTwinkling: true)
        .background(Color(hex: 0x1F2B42))
        .ignoresSafeArea()
}
