import SwiftUI
import Testing
@testable import Caffy

/// Which eras the reveal after onboarding shows, and where they go.
struct EraRevealTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// `count` eras, `months` apart, the last one still going on.
    private static func eras(_ count: Int, monthsApart months: Int = 6) -> [RevealedEra] {
        let start = calendar.date(from: DateComponents(year: 2015, month: 1, day: 10))!
        return (0..<count).map { index in
            RevealedEra(
                startDate: calendar.date(byAdding: .month, value: index * months, to: start)!,
                isCurrent: index == count - 1, photoID: "photo-\(index)", seed: "Era \(index)", palette: .rust
            )
        }
    }

    private static func plan(_ eras: [RevealedEra]) -> EraRevealPlan? {
        EraRevealPlan(eras: eras, calendar: calendar, locale: Locale(identifier: "en_AU"))
    }

    @Test func noErasMeansNoReveal() {
        #expect(Self.plan([]) == nil)
    }

    @Test(arguments: 1...2) func aFewErasOnlyShowTheNewest(count: Int) throws {
        let plan = try #require(Self.plan(Self.eras(count)))
        #expect(plan.prints.map(\.era.seed) == ["Era \(count - 1)"])
    }

    @Test(arguments: [3, 7, 12]) func everyEraLandsWhenTheyFit(count: Int) throws {
        let plan = try #require(Self.plan(Self.eras(count)))
        #expect(plan.prints.count == count)
        #expect(plan.prints.allSatisfy { $0.lands })
    }

    @Test(arguments: [13, 30, 36, 200]) func theRestFlyPast(count: Int) throws {
        let eras = Self.eras(count, monthsApart: 1)
        let plan = try #require(Self.plan(eras))
        #expect(plan.prints.count(where: \.lands) == EraRevealPlan.maxLanded)
        #expect(plan.prints.count == min(count, EraRevealPlan.maxLanded + EraRevealPlan.maxFlyingPast))
        #expect(plan.prints.first?.era == eras.first)
        #expect(plan.prints.last?.era == eras.last)
        #expect(plan.prints.first?.lands == true)
        #expect(plan.prints.last?.landing == .spot(.center, tilt: -3))
        // Oldest first, none twice.
        let dates = plan.prints.map(\.era.startDate)
        #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 < $1 })
        #expect(plan.prints.map(\.id) == Array(plan.prints.indices))
    }

    @Test(arguments: [1, 3, 12, 36, 200]) func throwingNeverDrags(count: Int) throws {
        let plan = try #require(Self.plan(Self.eras(count)))
        #expect(plan.interval <= EraRevealPlan.longestInterval)
        #expect(plan.interval * Double(plan.prints.count) <= EraRevealPlan.throwTime + 0.001)
    }

    @Test func aLongHistoryCountsYears() throws {
        let plan = try #require(Self.plan(Self.eras(7)))
        #expect(plan.prints.map(\.label) == ["2015", "2015", "2016", "2016", "2017", "2017", "Now"])
    }

    @Test func aShortHistoryCountsMonths() throws {
        let plan = try #require(Self.plan(Self.eras(4, monthsApart: 2)))
        #expect(plan.prints.map(\.label) == ["Jan 2015", "Mar 2015", "May 2015", "Now"])
    }

    /// A trip can start after the era the user is living through.
    @Test func onlyTheLastIsNow() throws {
        var eras = Self.eras(4, monthsApart: 2)
        eras.swapAt(2, 3)
        eras = zip(eras, Self.eras(4, monthsApart: 2)).map { era, dated in
            RevealedEra(startDate: dated.startDate, isCurrent: era.isCurrent, photoID: era.photoID, seed: era.seed, palette: era.palette)
        }
        let plan = try #require(Self.plan(eras))
        #expect(plan.prints.map(\.label) == ["Jan 2015", "Mar 2015", "May 2015", "Jul 2015"])
    }

    /// The burst moves without a jump between stages.
    @Test func burstIsContinuous() {
        let gather = EraReveal.Timing.gather
        #expect(BurstRelease(stage: .building, elapsed: 5) == BurstRelease(stage: .gathering, elapsed: 0))
        let pulledIn = BurstRelease(stage: .gathering, elapsed: gather)
        let letGo = BurstRelease(stage: .throwing, elapsed: 0)
        #expect(abs(pulledIn.stretch - letGo.stretch) < 0.001)
        #expect(pulledIn.hollow == letGo.hollow)
        #expect(letGo.opacity == 1)
        #expect(BurstRelease(stage: .throwing, elapsed: 2).opacity == 0)
    }

    /// Prints stay on screen, clear of the date, on phones and iPads.
    @Test(arguments: [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874), CGSize(width: 1032, height: 1376), CGSize(width: 950, height: 668)])
    func collageFitsTheScreen(size: CGSize) throws {
        let space = RevealSpace(
            size: size, insets: EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0), origin: .zero, burstOnScreen: nil
        )
        let plan = try #require(Self.plan(Self.eras(12)))
        for print in plan.prints {
            guard case .spot(let unit, _) = print.landing else { continue }
            let centre = space.point(unit)
            let frame = CGRect(x: centre.x, y: centre.y, width: 0, height: 0)
                .insetBy(dx: -space.printSide / 2, dy: -(space.printSide + RevealSpace.labelHeight) / 2)
            #expect(CGRect(origin: .zero, size: size).contains(frame))
            #expect(frame.maxY < space.dateY)
        }
    }
}
