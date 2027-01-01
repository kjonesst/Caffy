import Foundation
import Testing
@testable import Caffy

/// Tests for the month ruler beside the river, which is drawn in sections.
struct RiverRulerTests {
    /// Eras two months apart, with one long gap that breaks the ruler.
    private static func layout(eras: Int = 24) -> RiverLayout {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let dates = (0..<eras).map { index in
            calendar.date(byAdding: .month, value: -2 * index - (index > 4 ? 60 : 0), to: now)!
        }
        return RiverLayout(eraDates: dates, now: now, calendar: calendar)
    }

    private static func marks(_ layout: RiverLayout) -> RulerMarks {
        RulerMarks(layout: layout, stamps: layout.notches.indices.map { "Era \($0)" })
    }

    @Test func sectionsCoverTheWholeRulerWithoutGaps() {
        let layout = Self.layout()
        let marks = Self.marks(layout)
        #expect(layout.breaks.count == 1)
        #expect(marks.sections.count > 5)
        var bottom = 0.0
        for section in marks.sections {
            #expect(section.top == bottom)
            #expect(section.height > 0)
            bottom = section.top + section.height
        }
        #expect(bottom == layout.height)
    }

    @Test func everyLabelIsInEachSectionItShowsIn() {
        let layout = Self.layout()
        let marks = Self.marks(layout)
        let months = layout.ticks.compactMap { tick in
            tick.label.map { RulerMarks.Label(text: $0, y: tick.y, isStamp: false) }
        }
        let stamps = layout.notches.enumerated().map { RulerMarks.Label(text: "Era \($0.offset)", y: $0.element, isStamp: true) }
        #expect(!months.isEmpty)
        for label in months + stamps {
            for section in marks.sections {
                let shows = label.y + RulerMarks.labelReach > section.top
                    && label.y - RulerMarks.labelReach < section.top + section.height
                #expect(section.labels.contains(label) == shows)
            }
        }
    }

    @Test func onlySectionsNearTheScreenAreKept() {
        // Well down a long ruler: the screen, and a margin either side.
        let near = RulerMarks.sections(near: 10_000...10_800)
        #expect(Double(near.lowerBound) * RulerMarks.sectionHeight <= 10_000 - RulerMarks.margin)
        #expect(Double(near.upperBound) * RulerMarks.sectionHeight >= 10_800 + RulerMarks.margin)
        #expect(near.count <= 5)
        // At the top, and bouncing past it.
        #expect(RulerMarks.sections(near: 0...800).lowerBound == 0)
        #expect(RulerMarks.sections(near: -300...500).lowerBound == 0)
        #expect(RulerMarks.sections(near: -5_000 ... -4_200).isEmpty)
    }

    @Test func aRulerWithNoErasHasNothingToDraw() {
        #expect(RulerMarks(layout: RiverLayout(eraDates: [], now: .now), stamps: []).sections.isEmpty)
    }
}
