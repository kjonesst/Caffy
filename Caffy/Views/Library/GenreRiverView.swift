import SwiftUI

/// The genre river, the month ruler running down its left edge, and the eras'
/// `prints` resting on it.
///
/// The river keeps moving: it flows slowly on its own (not in Low Power
/// Mode), sways and leans as the page scrolls, and eases into its new shape
/// when an era's songs change. Reduce Motion keeps it still.
///
/// Tapping it sends a ripple along it and opens `RiverKeyCard`, which says
/// which genre each colour is. While that card is open, the river comes in
/// front of the prints, so all of its colours can be seen.
struct GenreRiverView<Prints: View>: View {
    let river: GenreRiver
    let layout: RiverLayout
    /// The date stamp beside each era's notch, such as "Apr\n2026".
    let stamps: [String]
    @ViewBuilder let prints: Prints

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The ruler never moves, so it's drawn once on its own and isn't
            // redrawn with every frame of the river.
            RiverRuler(layout: layout, stamps: stamps)
                .accessibilityHidden(true)
            FlowingRiver(river: river, height: layout.height, prints: prints)
        }
        .frame(height: layout.height)
    }
}

/// Where the river sits in the scroll view, read on every scroll frame.
private nonisolated struct ScrollPlace: Equatable {
    /// The river's top, from the top of the screen. Negative once scrolled past.
    var top: Double
    var viewportHeight: Double
    /// The river's top on the whole screen, for placing the genre card.
    var screenTop: Double
    var width: Double
}

/// The river's bands, animated, with the prints on top.
///
/// It's one continuous river, drawn in one `Canvas`. Only the part on screen
/// (plus a margin) is drawn each frame, so a long river costs no more to
/// animate than a short one.
///
/// While the genre card is open, the same river is drawn a second time above
/// the prints. Views can't fade from one layer to another, so that copy fades
/// in and out instead. The prints are in here so both copies share one clock,
/// and always line up.
private struct FlowingRiver<Prints: View>: View {
    let river: GenreRiver
    let height: Double
    let prints: Prints

    /// The river is drawn on a 390-point width, then stretched to fit.
    private static var designWidth: Double { 390.0 }
    /// Drawn this far past the screen's edges, so nothing pops in.
    private static var margin: Double { 140.0 }
    /// The river is sampled every this many points down the screen.
    private static var sampleSpacing: Double { 4.0 }
    private static var changeDuration: Double { 0.8 }
    /// The idle flow's frame rate: 30 a second.
    private static var idleFrameInterval: Double { 1.0 / 30 }
    /// How much band edges breathe while flowing.
    private static var breathing: Double { 0.035 }
    /// How far the river can lean while scrolling, in points.
    private static var maximumLean: Double { 12.0 }
    /// The rings from a tap: how many, how far apart they start, how long
    /// each lasts, and how far it spreads in points.
    private static var ringCount: Int { 3 }
    private static var ringDelay: Double { 0.13 }
    private static var ringDuration: Double { 0.9 }
    private static var ringReach: Double { 130.0 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The era card that's open over the Library, if any. `nil` in previews.
    @Environment(EraPresenter.self) private var presenter: EraPresenter?
    /// The card of genres the river opens. `nil` in previews.
    @Environment(RiverKeyPresenter.self) private var key: RiverKeyPresenter?

    @State private var place: ScrollPlace?
    /// Scroll speed in points a second, smoothed, and when it was last read.
    @State private var scrollSpeed = 0.0
    @State private var lastScroll = Date.distantPast

    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The flow's clock, held still while flow is paused so it doesn't jump.
    @State private var heldTime = Date.now.timeIntervalSinceReferenceDate
    /// How far the flow's clock runs behind the real one: the time spent
    /// paused so far, so it carries on from where it stopped.
    @State private var clockOffset = 0.0

    /// The shape being animated away from, and when the change began.
    @State private var previous: GenreRiver?
    @State private var changeStart: Date?

    /// Where the river was last tapped, and when its ripple began.
    @State private var tapPoint = CGPoint.zero
    @State private var rippleStart: Date?
    /// Counts taps on the river, for the haptic.
    @State private var taps = 0

    private var isFlowing: Bool { !reduceMotion && !isLowPower }

    /// Flowing, and not hidden under an era's card. The card covers nearly
    /// all of the river, and dims what's left, so it waits there.
    private var isMoving: Bool { isFlowing && presenter?.era == nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            bands
                .contentShape(.rect)
                .gesture(SpatialTapGesture().onEnded { tapped(at: $0.location) })
                .accessibilityElement()
                .accessibilityLabel("Genre river")
                .accessibilityValue(river.spokenSummary)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Lists the genres and their colours")
                .accessibilityAction { key?.open(river.bands, tapY: nil) }

            prints

            bandsInFront
        }
        .frame(height: height, alignment: .topLeading)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .onGeometryChange(for: ScrollPlace.self) { geometry in
            ScrollPlace(
                top: geometry.frame(in: .scrollView).minY,
                viewportHeight: Double(geometry.bounds(of: .scrollView)?.height ?? 844),
                screenTop: geometry.frame(in: .global).minY,
                width: geometry.size.width
            )
        } action: { newPlace in
            noteScroll(to: newPlace)
        }
        .onChange(of: river) { old, new in
            key?.update(new.bands)
            guard !reduceMotion else { return }
            previous = old
            changeStart = .now
        }
        .task(id: changeStart) {
            // Stop the timeline once the change has finished easing in.
            guard changeStart != nil else { return }
            try? await Task.sleep(for: .seconds(Self.changeDuration + 0.05))
            guard !Task.isCancelled else { return }
            previous = nil
            changeStart = nil
        }
        .task(id: rippleStart) {
            guard rippleStart != nil else { return }
            try? await Task.sleep(for: .seconds(GenreRiver.Ripple.duration + 0.05))
            guard !Task.isCancelled else { return }
            rippleStart = nil
        }
        .onDisappear { key?.dismiss() }
        .onChange(of: isMoving) { _, moving in
            let now = Date.now.timeIntervalSinceReferenceDate
            if moving {
                clockOffset = now - heldTime
            } else {
                heldTime = now - clockOffset
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange) {
                isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }

    /// The river above the prints, only while the genre card is open.
    private var bandsInFront: some View {
        let isOpen = key?.isOpen ?? false
        return ZStack {
            if isOpen {
                bands.transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: isOpen)
        // The river underneath takes the taps and speaks for both.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var bands: some View {
        let window = visibleWindow
        let isChanging = changeStart != nil || rippleStart != nil

        // The idle flow is slow enough to look the same at 30 frames a second,
        // so it runs at that rate. A change easing in, or a ripple, runs at
        // the full rate.
        // Scrolling redraws on every frame anyway, as `place` changes.
        let schedule = AnimationTimelineSchedule(
            minimumInterval: isChanging ? nil : Self.idleFrameInterval,
            paused: !isMoving && !isChanging
        )

        return TimelineView(schedule) { timeline in
            Canvas { context, size in
                draw(in: &context, size: size, window: window, date: timeline.date)
            }
        }
        .frame(height: max(0, window.upperBound - window.lowerBound))
        .offset(y: window.lowerBound)
        .frame(height: height, alignment: .top)
    }

    /// The stretch of the river to draw, in its own points.
    private var visibleWindow: ClosedRange<Double> {
        guard let place else { return 0...min(height, 1200) }
        let from = max(0, -place.top - Self.margin)
        let to = min(height, -place.top + place.viewportHeight + Self.margin)
        return from...max(from, to)
    }

    private func noteScroll(to newPlace: ScrollPlace) {
        let now = Date.now
        if let old = place {
            let elapsed = now.timeIntervalSince(lastScroll)
            if elapsed > 0, elapsed < 0.25 {
                let speed = (old.top - newPlace.top) / elapsed
                scrollSpeed = scrollSpeed * 0.7 + speed * 0.3
            } else {
                scrollSpeed = 0
            }
        }
        place = newPlace
        lastScroll = now
    }

    // MARK: - Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize, window: ClosedRange<Double>, date: Date) {
        guard !river.bands.isEmpty, window.upperBound > window.lowerBound, height > 0 else { return }

        let shape = currentShape(at: date)
        let flow = flow(at: date)
        let horizontalScale = size.width / Self.designWidth
        let top = window.lowerBound

        // Sample on a fixed grid down the whole river, so the outline doesn't
        // shimmer as the window slides.
        var ys = [window.lowerBound]
        var y = (window.lowerBound / Self.sampleSpacing).rounded(.up) * Self.sampleSpacing
        while y < window.upperBound {
            if y > ys[ys.count - 1] { ys.append(y) }
            y += Self.sampleSpacing
        }
        ys.append(window.upperBound)

        var lefts = Array(repeating: [CGPoint](), count: shape.bands.count)
        var rights = lefts
        for y in ys {
            let t = y / height
            let edges = GenreRiver.edges(widths: shape.widths(at: t), at: t, flow: flow)
            for (band, edge) in edges.enumerated() {
                lefts[band].append(CGPoint(x: edge.left * horizontalScale, y: y - top))
                rights[band].append(CGPoint(x: edge.right * horizontalScale, y: y - top))
            }
        }

        for (index, band) in shape.bands.enumerated() {
            var path = Path()
            path.addLines(lefts[index] + rights[index].reversed())
            path.closeSubpath()
            context.fill(path, with: .color(band.fill))
        }

        if let ripple = flow.ripple, let left = lefts.first, let right = rights.last {
            var outline = Path()
            outline.addLines(left + right.reversed())
            outline.closeSubpath()
            let point = CGPoint(x: tapPoint.x, y: tapPoint.y - top)
            drawRings(around: point, age: ripple.age, within: outline, in: context)
        }
    }

    /// Rings spreading from the tap, a little uneven as if drawn by hand, and
    /// kept inside the river. Cream over a faint dark edge, so they show on
    /// both light and dark bands.
    private func drawRings(around point: CGPoint, age: Double, within river: Path, in context: GraphicsContext) {
        var context = context
        context.clip(to: river)
        for ring in 0..<Self.ringCount {
            let progress = (age - Double(ring) * Self.ringDelay) / Self.ringDuration
            guard progress > 0, progress < 1 else { continue }
            let radius = 6 + (1 - pow(1 - progress, 2)) * Self.ringReach
            var path = Path()
            path.addLines((0..<60).map { step in
                let angle = Double(step) / 60 * 2 * .pi
                let uneven = 1 + 0.03 * sin(angle * 3 + Double(ring) * 2) + 0.02 * sin(angle * 5 + Double(ring))
                return CGPoint(x: point.x + cos(angle) * radius * uneven, y: point.y + sin(angle) * radius * uneven)
            })
            path.closeSubpath()
            let fade = 1 - progress
            context.stroke(path, with: .color(Theme.ink.opacity(0.35 * fade)), lineWidth: 5)
            context.stroke(path, with: .color(Theme.card.opacity(0.95 * fade)), lineWidth: 2.5)
        }
    }

    // MARK: - Tapping

    /// Ripples the river and opens the card that says which genre is which,
    /// if the tap landed on the river.
    private func tapped(at point: CGPoint) {
        guard let place, place.width > 0, height > 0 else { return }
        let x = point.x / place.width * Self.designWidth
        guard river.contains(x: x, at: point.y / height, flow: flow(at: .now)) else { return }
        taps += 1
        if !reduceMotion {
            tapPoint = point
            rippleStart = .now
        }
        key?.open(river.bands, tapY: place.screenTop + point.y)
    }

    /// The river's shape now: partway through a change, or settled.
    private func currentShape(at date: Date) -> GenreRiver.Blend {
        guard let previous, let changeStart else { return river.settled }
        let progress = min(1, max(0, date.timeIntervalSince(changeStart) / Self.changeDuration))
        let eased = (1 - cos(.pi * progress)) / 2
        return GenreRiver.blend(previous, river, progress: eased)
    }

    private func flow(at date: Date) -> GenreRiver.Flow {
        guard !reduceMotion else { return .still }
        var flow = GenreRiver.Flow()
        flow.time = isMoving ? date.timeIntervalSinceReferenceDate - clockOffset : heldTime
        flow.breathing = Self.breathing
        if let place {
            flow.scroll = -place.top
            let middle = -place.top + place.viewportHeight / 2
            flow.focus = (t: middle / height, span: place.viewportHeight / 2 / height)
        }
        // The lean follows scroll speed, then settles once scrolling stops.
        // It needs the timeline to settle, so it only leans while flowing.
        if isMoving {
            let settle = exp(-max(0, date.timeIntervalSince(lastScroll)) * 5)
            let lean = scrollSpeed * 0.012 * settle
            flow.lean = min(Self.maximumLean, max(-Self.maximumLean, lean))
        }
        if let rippleStart {
            flow.ripple = GenreRiver.Ripple(y: tapPoint.y, height: height, age: date.timeIntervalSince(rippleStart))
        }
        return flow
    }
}

/// The month ruler down the river's left edge, with each era's date stamp.
private struct RiverRuler: View {
    let layout: RiverLayout
    let stamps: [String]

    var body: some View {
        Canvas { context, _ in
            drawRuler(in: &context)
        }
        .frame(height: layout.height)
        .allowsHitTesting(false)
    }

    private func drawRuler(in context: inout GraphicsContext) {
        var line = Path()
        var minor = Path()
        var major = Path()

        for tick in layout.ticks {
            if tick.isQuarter {
                major.move(to: CGPoint(x: 9, y: tick.y))
                major.addLine(to: CGPoint(x: 18, y: tick.y))
            } else {
                minor.move(to: CGPoint(x: 9, y: tick.y))
                minor.addLine(to: CGPoint(x: 14, y: tick.y))
            }
            if let label = tick.label {
                drawLabel(label, y: tick.y, size: 9, opacity: 0.7, in: &context)
            }
        }

        // The spine, with a chevron pointing at each era's date.
        var breaks = layout.breaks[...]
        line.move(to: CGPoint(x: 6, y: 0))
        for (notch, stamp) in zip(layout.notches, stamps) {
            if let breakTop = breaks.first, notch > breakTop {
                line.addLine(to: CGPoint(x: 6, y: breakTop))
                line.move(to: CGPoint(x: 6, y: breakTop + 60))
                minor.move(to: CGPoint(x: 2, y: breakTop + 24))
                minor.addLine(to: CGPoint(x: 10, y: breakTop + 18))
                minor.move(to: CGPoint(x: 2, y: breakTop + 36))
                minor.addLine(to: CGPoint(x: 10, y: breakTop + 30))
                breaks = breaks.dropFirst()
            }
            line.addLine(to: CGPoint(x: 6, y: notch - 14))
            line.addLine(to: CGPoint(x: 15, y: notch))
            line.addLine(to: CGPoint(x: 6, y: notch + 14))
            major.move(to: CGPoint(x: 15, y: notch))
            major.addLine(to: CGPoint(x: 21, y: notch))
            drawLabel(stamp, y: notch, size: 10, opacity: 1, medium: true, in: &context)
        }
        line.addLine(to: CGPoint(x: 6, y: layout.height))

        var rulerContext = context
        rulerContext.opacity = 0.5
        rulerContext.stroke(line, with: .color(Theme.ink), lineWidth: 1.5)
        rulerContext.stroke(minor, with: .color(Theme.ink), lineWidth: 1)
        rulerContext.stroke(major, with: .color(Theme.ink), lineWidth: 1.75)
    }

    private func drawLabel(
        _ text: String,
        y: Double,
        size: CGFloat,
        opacity: Double,
        medium: Bool = false,
        in context: inout GraphicsContext
    ) {
        let label = Text(text)
            .font(Theme.text(size, weight: medium ? .semibold : .medium, relativeTo: .caption2))
            .foregroundStyle(Theme.inkSoft.opacity(opacity))
        context.draw(label, at: CGPoint(x: 23, y: y), anchor: .leading)
    }
}
