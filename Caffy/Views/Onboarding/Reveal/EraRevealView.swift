import SwiftData
import SwiftUI

/// Draws the era reveal over the whole app (see `EraReveal`).
///
/// It fades in exactly over onboarding's last step: the same paper, and the
/// same burst in the same place. Home is put behind it while nothing moves.
struct EraRevealView: View {
    let reveal: EraReveal

    @Environment(\.modelContext) private var modelContext
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    /// Onboarding's look, kept when Home turns the screen light behind it.
    @State private var startScheme: ColorScheme?
    @State private var startDate = Date.now
    @State private var topCovers = TopCovers.shared.covers

    private static let burstLayout = BurstLayout(
        count: MemoryBurstStyle.tentacleCount, seed: MemoryBurstStyle.seed,
        particleRatio: MemoryBurstStyle.particleRatio, chipCount: MemoryBurstStyle.maxTipArtwork
    )

    /// How big photos are loaded. The newest one grows, so it's bigger.
    static func photoSize(isNewest: Bool) -> CGSize {
        isNewest ? CGSize(width: 320, height: 320) : CGSize(width: 150, height: 150)
    }

    private var scheme: ColorScheme { startScheme ?? colorScheme }
    private var isCalm: Bool { reduceMotion || voiceOver }

    var body: some View {
        GeometryReader { safe in
            let insets = safe.safeAreaInsets
            GeometryReader { full in
                layers(RevealSpace(
                    size: full.size, insets: insets,
                    origin: full.frame(in: .global).origin, burstOnScreen: reveal.burstFrame
                ))
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, scheme)
        .contentShape(.rect)
        .onTapGesture { reveal.skip() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(OnboardingCopy.Ready.building))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text(OnboardingCopy.Ready.skipRevealHint))
        .accessibilityAction { reveal.skip() }
        .sensoryFeedback(.impact(weight: .light), trigger: reveal.landedCount) { _, count in count > 0 }
        .sensoryFeedback(.impact(weight: .medium), trigger: reveal.stage) { _, stage in stage == .landed }
        .onAppear { startScheme = colorScheme }
        .task { await reveal.play(in: modelContext, displayScale: displayScale, isCalm: isCalm) }
    }

    private func layers(_ space: RevealSpace) -> some View {
        ZStack {
            paper(space)
            if reveal.stage < .opening {
                filaments(space)
                centrePrints(space)
                caption(space)
            }
            if let plan = reveal.plan {
                dateLabel(plan, in: space)
                ForEach(plan.prints.dropLast()) { print in
                    olderPrint(print, in: space)
                }
                if let newest = plan.prints.last {
                    newestPrint(newest, in: space)
                }
            }
        }
        .frame(width: space.size.width, height: space.size.height)
    }

    // MARK: Paper

    /// Onboarding's paper, with a hole that opens onto Home at the end.
    private func paper(_ space: RevealSpace) -> some View {
        let isOpen = reveal.stage >= .opening
        let hole = RevealHole(centre: space.collageCentre, radius: isOpen ? space.reach : 0)
        return OnboardingBackground()
            .mask { hole.fill(style: FillStyle(eoFill: true)) }
    }

    // MARK: Burst

    private func filaments(_ space: RevealSpace) -> some View {
        TimelineView(.animation(minimumInterval: reveal.stage == .building ? MemoryBurstStyle.breathFrameInterval : nil, paused: isCalm)) { timeline in
            let motion = BurstRelease(stage: reveal.stage, elapsed: timeline.date.timeIntervalSince(reveal.stageStart))
            if motion.opacity > 0 {
                BurstFilaments(
                    layout: Self.burstLayout,
                    tipArtwork: topCovers.dropFirst().prefix(MemoryBurstStyle.maxTipArtwork).map(\.image),
                    // Well past settled, so every filament is out.
                    elapsed: 60 + max(0, timeline.date.timeIntervalSince(startDate)),
                    breath: isCalm ? 0 : 1,
                    color: scheme == .dark ? MemoryBurstStyle.darkFilament : MemoryBurstStyle.lightFilament,
                    stretch: motion.stretch,
                    hollow: motion.hollow,
                    area: space.burst
                )
                .opacity(motion.opacity)
            }
        }
    }

    private func centrePrints(_ space: RevealSpace) -> some View {
        let scale = switch reveal.stage {
        case .building: 1.0
        case .gathering: 0.72
        default: 0.3
        }
        return BurstPrints(
            photo: StarterPhoto.sunset, artwork: topCovers[0].image,
            side: min(space.burst.width, space.burst.height) * MemoryBurstStyle.printSide
        )
        .scaleEffect(scale)
        .opacity(reveal.stage < .throwing ? 1 : 0)
        .position(x: space.burst.midX, y: space.burst.midY)
    }

    /// The last step's line, which stays only while there's something to wait for.
    private func caption(_ space: RevealSpace) -> some View {
        BuildingCaption(stage: OnboardingCopy.Ready.buildingStages.count - 1)
            .frame(width: space.size.width)
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: 0, alignment: .top)
            .position(x: space.size.width / 2, y: space.burst.maxY + BuildingCaption.spacing)
            .opacity(reveal.stage == .building ? 1 : 0)
    }

    // MARK: Prints

    private func olderPrint(_ print: EraRevealPlan.Print, in space: RevealSpace) -> some View {
        let isOut = print.id < reveal.thrown
        // Those that flew past stay gone: from above the screen they'd fall
        // back into it.
        let falls = reveal.stage >= .opening && print.lands
        let side = space.printSide
        let place: CGPoint
        let tilt: Double
        switch print.landing {
        case .spot(let point, let angle):
            place = space.point(point)
            tilt = angle
        case .past(let angle):
            place = CGPoint(
                x: space.burst.midX + cos(angle) * space.reach,
                y: space.burst.midY + sin(angle) * space.reach
            )
            tilt = 40
        }

        return VStack(spacing: 0) {
            photo(of: print, isNewest: false)
                .frame(width: side - 10, height: side - 10)
                .padding(5)
            printLabel(print.label)
                .frame(height: RevealSpace.labelHeight)
        }
        .frame(width: side, height: side + RevealSpace.labelHeight)
        .sticker(Theme.card, radius: Theme.Radius.photo)
        .rotationEffect(.degrees(isOut ? tilt + (falls ? tilt * 3 : 0) : tilt - 80))
        .scaleEffect(isOut ? 1 : 0.25)
        .opacity(isOut ? 1 : 0)
        .position(isOut ? place : CGPoint(x: space.burst.midX, y: space.burst.midY))
        // Off the bottom, as Home comes in behind.
        .offset(y: falls ? space.size.height : 0)
    }

    /// The newest era's print, which grows into Home's first card.
    private func newestPrint(_ print: EraRevealPlan.Print, in space: RevealSpace) -> some View {
        let isOut = print.id < reveal.thrown
        let card = reveal.stage >= .opening ? reveal.cardFrame.map(space.local) : nil
        let isCard = card != nil
        let side = space.printSide * 1.3
        // A card runs on below the screen; the part nobody sees isn't drawn.
        let size = card.map { CGSize(width: $0.width, height: min($0.height, space.size.height + 40 - $0.minY)) }
            ?? CGSize(width: side, height: side + RevealSpace.labelHeight)
        let place = card.map { CGPoint(x: $0.midX, y: $0.minY + size.height / 2) }
            ?? (isOut ? space.collageCentre : CGPoint(x: space.burst.midX, y: space.burst.midY))
        let shape = RoundedRectangle(cornerRadius: isCard ? Theme.Radius.lg : Theme.Radius.photo, style: .continuous)
        let tilt: Double = if case .spot(_, let angle) = print.landing { angle } else { 0 }

        return VStack(spacing: 0) {
            photo(of: print, isNewest: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .padding(6)
            printLabel(print.label)
                .frame(height: RevealSpace.labelHeight)
        }
        // The photo gives way to the card's colour as it grows.
        .opacity(isCard ? 0 : 1)
        .frame(width: size.width, height: size.height)
        .background {
            ZStack {
                shape.fill(Theme.card)
                shape.fill(print.era.palette.paper).opacity(isCard ? 1 : 0)
            }
        }
        .overlay { shape.strokeBorder(Theme.line, lineWidth: Theme.Stroke.bold) }
        .clipShape(shape)
        .rotationEffect(.degrees(isCard ? 0 : isOut ? tilt : tilt - 80))
        .scaleEffect(isOut ? 1 : 0.25)
        .opacity(isOut ? 1 : 0)
        .position(place)
    }

    private func photo(of print: EraRevealPlan.Print, isNewest: Bool) -> some View {
        PhotoThumbnail(
            assetIdentifier: print.era.photoID, seed: print.era.seed,
            size: Self.photoSize(isNewest: isNewest), showsIcon: false
        )
    }

    private func printLabel(_ text: String) -> some View {
        Text(text)
            .font(Theme.caption)
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 5)
            .padding(.bottom, 4)
            // A print's border doesn't grow with the text size.
            .dynamicTypeSize(...DynamicTypeSize.large)
    }

    // MARK: Date

    /// Counts up to now as the eras come out.
    private func dateLabel(_ plan: EraRevealPlan, in space: RevealSpace) -> some View {
        let shown = plan.prints[max(0, min(reveal.thrown, plan.prints.count) - 1)]
        return Text(shown.label)
            .font(Theme.display(44, relativeTo: .largeTitle))
            .contentTransition(.numericText())
            .foregroundStyle(OnboardingStyle.palette(for: scheme).title)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: space.size.width - 2 * OnboardingStyle.horizontalPadding)
            .opacity(reveal.thrown > 0 && reveal.stage == .throwing ? 1 : 0)
            // Gone before the prints fall past it.
            .animation(.easeOut(duration: 0.15), value: reveal.stage)
            .position(x: space.size.width / 2, y: space.dateY)
    }
}

// MARK: - Geometry

/// Where everything in the reveal goes, in the reveal's own coordinates.
nonisolated struct RevealSpace {
    static let labelHeight = 22.0
    /// Room at the bottom for the date.
    private static let dateHeight = 88.0

    let size: CGSize
    let burst: CGRect
    /// Where the prints land.
    let collage: CGRect
    let printSide: Double
    let dateY: Double
    private let origin: CGPoint

    /// - Parameters:
    ///   - origin: the reveal's own origin on screen.
    ///   - burstOnScreen: the last step's burst. `nil` puts one near the top.
    init(size: CGSize, insets: EdgeInsets, origin: CGPoint, burstOnScreen: CGRect?) {
        self.size = size
        self.origin = origin
        burst = burstOnScreen?.offsetBy(dx: -origin.x, dy: -origin.y)
            ?? CGRect(x: 0, y: insets.top, width: size.width, height: size.height * 0.45)
        let bottom = size.height - insets.bottom - Self.dateHeight
        collage = CGRect(
            x: insets.leading, y: insets.top + 8,
            width: max(0, size.width - insets.leading - insets.trailing), height: max(0, bottom - insets.top - 8)
        )
        printSide = max(40, min(collage.width * 0.3, collage.height * 0.22, 190))
        dateY = bottom + Self.dateHeight / 2
    }

    var collageCentre: CGPoint { point(.center) }

    /// Far enough from anywhere on screen to be off it.
    var reach: Double { hypot(size.width, size.height) }

    /// A place in the collage, for the middle of a print that stays inside it.
    func point(_ unit: UnitPoint) -> CGPoint {
        let inset = printSide / 2 + 8
        let area = collage.insetBy(dx: inset, dy: inset + Self.labelHeight / 2)
        return CGPoint(x: area.minX + area.width * unit.x, y: area.minY + area.height * unit.y)
    }

    func local(_ frame: CGRect) -> CGRect { frame.offsetBy(dx: -origin.x, dy: -origin.y) }
}

/// How the burst's filaments move once the reveal takes over: pulled in, then
/// let go, past the edges of the screen.
nonisolated struct BurstRelease: Equatable {
    var stretch = 1.0
    /// How far out the filaments start, as a multiple of their usual place.
    var hollow = 1.0
    var opacity = 1.0

    private static let pulledIn = 0.18
    private static let releaseTime = 0.9

    init(stage: EraReveal.Stage, elapsed: Double) {
        switch stage {
        case .building:
            break
        case .gathering:
            let t = min(max(elapsed / EraReveal.Timing.gather, 0), 1)
            stretch = 1 + (Self.pulledIn - 1) * (t * t * (3 - 2 * t))
        case .throwing:
            let t = min(max(elapsed / Self.releaseTime, 0), 1)
            let eased = 1 - pow(1 - t, 3)
            stretch = Self.pulledIn + 1.6 * eased
            hollow = 1 + 9 * eased
            opacity = 1 - t
        case .opening, .landed:
            opacity = 0
        }
    }
}

/// Everything except a circle. Fill it with the even-odd rule.
private struct RevealHole: Shape {
    let centre: CGPoint
    var radius: Double

    var animatableData: Double {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        // A spring can pass zero on its way.
        let radius = max(0, radius)
        path.addEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
        return path
    }
}
