import SwiftUI

/// The month ruler down the river's left edge, with each era's date stamp.
///
/// It's drawn in short sections, and only those near the screen exist. Each
/// is drawn once as it comes near, then just moves with the page. As one tall
/// canvas, the whole ruler was drawn again and again while scrolling.
struct RiverRuler: View {
    private let marks: RulerMarks

    @State private var nearby: Range<Int>

    /// - Parameter stamps: The date stamp beside each era's notch.
    init(layout: RiverLayout, stamps: [String]) {
        marks = RulerMarks(layout: layout, stamps: stamps)
        // Until the first measurement, the top of the ruler.
        _nearby = State(initialValue: RulerMarks.sections(near: 0...1000))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(nearby.clamped(to: marks.sections.indices), id: \.self) { index in
                RulerSection(section: marks.sections[index], lines: marks.lines)
                    .padding(.top, marks.sections[index].top)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: marks.height, alignment: .top)
        .allowsHitTesting(false)
        // Only a change of sections updates anything.
        .onGeometryChange(for: Range<Int>.self) { geometry in
            guard let visible = geometry.bounds(of: .scrollView) else { return 0..<Int.max }
            return RulerMarks.sections(near: visible.minY...visible.maxY)
        } action: { sections in
            nearby = sections
        }
    }
}

/// Everything drawn on the ruler, worked out once.
nonisolated struct RulerMarks: Equatable {
    struct Label: Equatable {
        let text: String
        let y: Double
        /// An era's date stamp, rather than a month.
        let isStamp: Bool
    }

    /// The ruler's lines, in the whole ruler's coordinates. Every section
    /// draws these and shows its own part, so they join up without a seam.
    struct Lines: Equatable {
        /// The line down the edge, with a chevron pointing at each era's date.
        var spine = Path()
        var minor = Path()
        var major = Path()
    }

    struct Section: Equatable {
        let top: Double
        let height: Double
        /// The labels that show in this section. One across the edge of two
        /// is in both.
        var labels: [Label]
    }

    static let sectionHeight = 500.0
    /// Sections this far beyond the screen are kept, so a fast flick doesn't
    /// outrun them.
    static let margin = 500.0
    /// The most a label reaches above or below its middle, with room for
    /// two lines of the largest text.
    static let labelReach = 50.0

    private(set) var lines = Lines()
    private(set) var sections: [Section] = []
    let height: Double

    init(layout: RiverLayout, stamps: [String]) {
        height = layout.height
        var labels: [Label] = []

        for tick in layout.ticks {
            if tick.isQuarter {
                lines.major.move(to: CGPoint(x: 9, y: tick.y))
                lines.major.addLine(to: CGPoint(x: 18, y: tick.y))
            } else {
                lines.minor.move(to: CGPoint(x: 9, y: tick.y))
                lines.minor.addLine(to: CGPoint(x: 14, y: tick.y))
            }
            if let label = tick.label {
                labels.append(Label(text: label, y: tick.y, isStamp: false))
            }
        }

        var breaks = layout.breaks[...]
        lines.spine.move(to: CGPoint(x: 6, y: 0))
        for (notch, stamp) in zip(layout.notches, stamps) {
            if let breakTop = breaks.first, notch > breakTop {
                lines.spine.addLine(to: CGPoint(x: 6, y: breakTop))
                lines.spine.move(to: CGPoint(x: 6, y: breakTop + 60))
                lines.minor.move(to: CGPoint(x: 2, y: breakTop + 24))
                lines.minor.addLine(to: CGPoint(x: 10, y: breakTop + 18))
                lines.minor.move(to: CGPoint(x: 2, y: breakTop + 36))
                lines.minor.addLine(to: CGPoint(x: 10, y: breakTop + 30))
                breaks = breaks.dropFirst()
            }
            lines.spine.addLine(to: CGPoint(x: 6, y: notch - 14))
            lines.spine.addLine(to: CGPoint(x: 15, y: notch))
            lines.spine.addLine(to: CGPoint(x: 6, y: notch + 14))
            lines.major.move(to: CGPoint(x: 15, y: notch))
            lines.major.addLine(to: CGPoint(x: 21, y: notch))
            labels.append(Label(text: stamp, y: notch, isStamp: true))
        }
        lines.spine.addLine(to: CGPoint(x: 6, y: layout.height))

        sections = stride(from: 0, to: height, by: Self.sectionHeight).map { top in
            Section(top: top, height: min(Self.sectionHeight, height - top), labels: [])
        }
        for label in labels {
            for index in Self.sections(from: label.y - Self.labelReach, to: label.y + Self.labelReach)
            where sections.indices.contains(index) {
                sections[index].labels.append(label)
            }
        }
    }

    /// The sections on or near the screen, when `visible` is the part of the
    /// ruler on it. May run past the last section.
    static func sections(near visible: ClosedRange<Double>) -> Range<Int> {
        sections(from: visible.lowerBound - margin, to: visible.upperBound + margin)
    }

    private static func sections(from top: Double, to bottom: Double) -> Range<Int> {
        let first = max(0, Int((top / sectionHeight).rounded(.down)))
        return first..<max(first, Int((bottom / sectionHeight).rounded(.up)))
    }
}

/// One stretch of the ruler.
private struct RulerSection: View {
    let section: RulerMarks.Section
    let lines: RulerMarks.Lines

    /// Room for the labels at the largest text size. Narrower than the
    /// screen, so a section takes little memory.
    private static let width = 160.0

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: 0, y: -section.top)
            for label in section.labels {
                draw(label, in: context)
            }
            context.opacity = 0.5
            context.stroke(lines.spine, with: .color(Theme.ink), lineWidth: 1.5)
            context.stroke(lines.minor, with: .color(Theme.ink), lineWidth: 1)
            context.stroke(lines.major, with: .color(Theme.ink), lineWidth: 1.75)
        }
        .frame(width: Self.width, height: section.height)
    }

    private func draw(_ label: RulerMarks.Label, in context: GraphicsContext) {
        let text = Text(label.text)
            .font(Theme.text(label.isStamp ? 10 : 9, weight: label.isStamp ? .semibold : .medium, relativeTo: .caption2))
            .foregroundStyle(Theme.inkSoft.opacity(label.isStamp ? 1 : 0.7))
        context.draw(text, at: CGPoint(x: 23, y: label.y), anchor: .leading)
    }
}
