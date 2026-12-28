import SwiftUI
import Testing
@testable import Caffy

/// Where the main button's fill and sun stop on each onboarding step.
@MainActor
struct OnboardingProgressTests {
    private static let count = OnboardingStep.count

    /// "Continue" at the default text size on an iPhone 17e.
    private nonisolated static let phone = OnboardingFillTrack(width: 342, labelEnd: 106, arrowStart: 301, arrowWidth: 17)

    private static func stops(_ track: OnboardingFillTrack) -> [OnboardingFillTrack.Stop] {
        OnboardingStep.allCases.map { track.stop(at: $0.position, of: count) }
    }

    @Test func stepsCountFromOneToEight() {
        #expect(OnboardingStep.allCases.map { $0.position } == Array(1...8))
        #expect(OnboardingStep.count == 8)
    }

    @Test(arguments: [phone, OnboardingFillTrack(width: 900, labelEnd: 120, arrowStart: 850, arrowWidth: 20)])
    func everyStepMovesForward(track: OnboardingFillTrack) {
        let stops = Self.stops(track)
        for (from, to) in zip(stops, stops.dropFirst()) {
            #expect(to.front > from.front)
            #expect(to.sun > from.sun)
        }
        #expect(stops.allSatisfy { $0.showsSun })
    }

    @Test func startsPlainAndEndsFull() throws {
        let stops = Self.stops(Self.phone)
        let first = try #require(stops.first)
        let last = try #require(stops.last)
        // Nothing shows on the first button, not even the ink lines' width.
        #expect(first.front < -4)
        #expect(first.sun + OnboardingFillTrack.sunRadius < -2)
        #expect(last.front > Self.phone.width)
        // Behind the arrow.
        #expect(last.sun == Self.phone.arrowStart + Self.phone.arrowWidth / 2)
    }

    @Test func middleStepsAreEvenAndClearOfLabelAndArrow() {
        let middle = Self.stops(Self.phone).dropFirst().dropLast()
        let gaps = zip(middle, middle.dropFirst()).map { $1.sun - $0.sun }
        for gap in gaps { #expect(abs(gap - gaps[0]) < 0.001) }
        for stop in middle {
            #expect(stop.sun - OnboardingFillTrack.sunRadius > Self.phone.labelEnd)
            #expect(stop.sun + OnboardingFillTrack.sunRadius < Self.phone.arrowStart)
        }
    }

    /// A label so large it reaches the arrow: no sun to cover it, and the fill
    /// still moves on every step.
    @Test func hugeLabelsHideTheSun() {
        let stops = Self.stops(OnboardingFillTrack(width: 342, labelEnd: 280, arrowStart: 290, arrowWidth: 28))
        #expect(stops.dropFirst().dropLast().allSatisfy { !$0.showsSun })
        // The arrow is white, so the mustard stays off it until the sun's behind it.
        #expect(stops.dropLast().allSatisfy { $0.front < 290 })
        for (from, to) in zip(stops, stops.dropFirst()) { #expect(to.front > from.front) }
    }

    /// "Turn on notifications" leaves no room for even stops on a small iPhone,
    /// but its own stop, the last before the end, still clears the label.
    @Test func longLabelKeepsTheSunOnTheStepBeforeTheLast() {
        let track = OnboardingFillTrack(width: 327, labelEnd: 211, arrowStart: 286, arrowWidth: 17)
        let step = OnboardingStep.notifications
        #expect(step.position == Self.count - 1)
        let stop = track.stop(at: step.position, of: Self.count)
        #expect(stop.showsSun)
        #expect(stop.sun - OnboardingFillTrack.sunRadius > track.labelEnd)
        #expect(stop.sun + OnboardingFillTrack.sunRadius < track.arrowStart)
        // Where "Continue" stops on the same step, so nothing jumps after an answer.
        let short = OnboardingFillTrack(width: 327, labelEnd: 106, arrowStart: 286, arrowWidth: 17)
        #expect(short.stop(at: step.position, of: Self.count) == stop)
    }

    /// On a wide, short stage the drawing keeps its top and leaves room at the
    /// sides for `land`; on a phone it covers the stage.
    @Test func wideStagesKeepTheTopOfTheDrawing() {
        let frame = CGSize(width: 1440, height: 760)
        let duo = SceneStageSize(width: 850, height: 160)
        let wide = SceneSpace(frame: frame, in: duo, focus: 728, at: 0.56, keeping: 580)
        #expect(wide.isWide)
        #expect(580 * wide.scale <= duo.height + 0.001)
        // The copies either side reach the stage's edges.
        #expect(wide.origin.x - (frame.width - 1) * wide.scale <= 0)
        #expect(wide.origin.x + (2 * frame.width - 1) * wide.scale >= duo.width)

        let iPhone = SceneStageSize(width: 390, height: 245)
        let tall = SceneSpace(frame: frame, in: iPhone, focus: 728, at: 0.56, keeping: 580)
        #expect(!tall.isWide)
        #expect(tall.origin.x <= 0)
        #expect(tall.origin.x + frame.width * tall.scale >= iPhone.width - 0.001)
    }

    /// Every person and layer the scenes ask for is in the asset catalog.
    @Test func sceneArtworkExists() {
        let people: [ScenePerson] = [
            .mustardHeadphones, .holdingPhone, .shrugging, .tealHoodie, .braids, .redHeadphones, .hat,
            .buns, .gamer, .fringe, .silverHair, .oliveHeadphones, .topBun, .stripes,
        ]
        let boiling = ["RoadMountains", "RoadLane", "RoadPlantLeft", "RoadPlantRight"].flatMap { name in (0..<3).map { "\(name)\($0)" } }
        let layers = [
            "SunsetSun", "SunsetSunRing", "SunsetBird1", "SunsetBird2", "SunsetSea", "SunsetGlint1", "SunsetGlint2",
            "SunsetSand", "RoadGround", "RoadMark", "PrintSunset", "PrintGig", "CaffyAppIcon",
        ]
        for name in people.map({ "Person\($0.rawValue)" }) + boiling + layers {
            #expect(UIImage(named: name) != nil, "\(name)")
        }
    }

    /// With Reduce Motion the clock has no time, and nothing moves.
    @Test func stillClockHoldsEverything() {
        let still = SceneClock(seconds: nil)
        #expect(still.loop(3, offset: 1) == nil)
        #expect(still.sway(2, offset: 1) == 0)
        let running = SceneClock(seconds: 7.5)
        #expect(running.loop(3) == 0.5)
        #expect(abs(running.sway(2, offset: 0.5)) <= 1)
    }
}
