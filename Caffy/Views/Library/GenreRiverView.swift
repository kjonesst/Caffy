import SwiftUI

/// The genre river and the month ruler running down its left edge.
///
/// The river keeps moving: it flows slowly on its own (not in Low Power
/// Mode), sways and leans as the page scrolls, and eases into its new shape
/// when an era's songs change. Reduce Motion keeps it still.
struct GenreRiverView: View {
    let river: GenreRiver
    let layout: RiverLayout
    /// The date stamp beside each era's notch, such as "Apr\n2026".
    let stamps: [String]

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The ruler never moves, so it's drawn once on its own and isn't
            // redrawn with every frame of the river.
            RiverRuler(layout: layout, stamps: stamps)
            FlowingRiver(river: river, height: layout.height)
        }
        .frame(height: layout.height)
        .accessibilityElement()
        .accessibilityLabel("Genre river")
        .accessibilityValue(river.spokenSummary)
    }
}

/// Where the river sits in the scroll view, read on every scroll frame.
private nonisolated struct ScrollPlace: Equatable {
    /// The river's top, from the top of the screen. Negative once scrolled past.
    var top: Double
    var viewportHeight: Double
}

/// The river's bands and names, animated.
///
/// It's one continuous river, drawn in one `Canvas`. Only the part on screen
/// (plus a margin) is drawn each frame, so a long river costs no more to
/// animate than a short one.
private struct FlowingRiver: View {
    let river: GenreRiver
    let height: Double

    /// The river is drawn on a 390-point width, then stretched to fit.
    private static let designWidth = 390.0
    /// Drawn this far past the screen's edges, so nothing pops in.
    private static let margin = 140.0
    /// The river is sampled every this many points down the screen.
    private static let sampleSpacing = 4.0
    private static let changeDuration = 0.8
    /// The idle flow's frame rate: 30 a second.
    private static let idleFrameInterval = 1.0 / 30
    /// How much band edges breathe while flowing.
    private static let breathing = 0.035
    /// How far the river can lean while scrolling, in points.
    private static let maximumLean = 12.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The era card that's open over the Library, if any. `nil` in previews.
    @Environment(EraPresenter.self) private var presenter: EraPresenter?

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

    private var isFlowing: Bool { !reduceMotion && !isLowPower }

    /// Flowing, and not hidden under an era's card. The card covers nearly
    /// all of the river, and dims what's left, so it waits there.
    private var isMoving: Bool { isFlowing && presenter?.era == nil }

    var body: some View {
        let window = visibleWindow
        let isChanging = changeStart != nil

        // The idle flow is slow enough to look the same at 30 frames a second,
        // so it runs at that rate. A change easing in runs at the full rate.
        // Scrolling redraws on every frame anyway, as `place` changes.
        let schedule = AnimationTimelineSchedule(
            minimumInterval: isChanging ? nil : Self.idleFrameInterval,
            paused: !isMoving && !isChanging
        )

        TimelineView(schedule) { timeline in
            Canvas { context, size in
                draw(in: &context, size: size, window: window, date: timeline.date)
            } symbols: {
                // Laid out once and reused every frame, rather than set again
                // as text on each one.
                ForEach(labelBands, id: \.name) { band in
                    Text(band.name)
                        .font(Theme.text(12, weight: .semibold, relativeTo: .caption))
                        .foregroundStyle(band.ink)
                        .tag(band.name)
                }
            }
        }
        .frame(height: max(0, window.upperBound - window.lowerBound))
        .offset(y: window.lowerBound)
        .frame(height: height, alignment: .top)
        .allowsHitTesting(false)
        .onGeometryChange(for: ScrollPlace.self) { geometry in
            ScrollPlace(
                top: geometry.frame(in: .scrollView).minY,
                viewportHeight: Double(geometry.bounds(of: .scrollView)?.height ?? 844)
            )
        } action: { newPlace in
            noteScroll(to: newPlace)
        }
        .onChange(of: river) { old, _ in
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

    /// Every band that can have a name on screen: the river's, and any
    /// leaving it while a change eases in.
    private var labelBands: [GenreRiver.Band] {
        let names = Set(river.bands.map(\.name))
        let leaving = (previous?.bands ?? []).filter { !names.contains($0.name) }
        return (river.bands + leaving).filter { $0.labelPosition != nil }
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

        drawLabels(of: shape, flow: flow, window: window, horizontalScale: horizontalScale, in: &context)
    }

    /// Each band's name, fading and rising in as it nears the middle of the
    /// screen.
    private func drawLabels(
        of shape: GenreRiver.Blend,
        flow: GenreRiver.Flow,
        window: ClosedRange<Double>,
        horizontalScale: Double,
        in context: inout GraphicsContext
    ) {
        let middle = place.map { -$0.top + $0.viewportHeight / 2 }
        let halfScreen = (place?.viewportHeight ?? 844) / 2

        for (index, band) in shape.bands.enumerated() {
            guard let position = band.labelPosition else { continue }
            let y = position * height
            guard window.contains(y) else { continue }

            // Leaving bands fade their names with them.
            let widths = shape.widths(at: position)
            let presence = min(1, widths[index] / GenreRiver.minimumLabelWidth)
            guard presence > 0.05 else { continue }

            var alive = 1.0
            if !reduceMotion, let middle {
                let distance = abs(y - middle) / halfScreen
                alive = min(1, max(0, (1.15 - distance) / 0.5))
            }

            guard let label = context.resolveSymbol(id: band.name) else { continue }
            let edge = GenreRiver.edges(widths: widths, at: position, flow: flow)[index]
            let x = (edge.left + edge.right) / 2 * horizontalScale

            var labelContext = context
            labelContext.opacity = presence * (0.3 + 0.7 * alive)
            labelContext.draw(label, at: CGPoint(x: x, y: y - window.lowerBound + (1 - alive) * 6))
        }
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
