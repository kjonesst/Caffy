import SwiftUI
import Testing
@testable import Caffy

/// Tests for `TimeAway`, which decides whether becoming active means the user
/// has come back to Caffy.
struct TimeAwayTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Runs through `phases`, `seconds` apart, and returns how often it said
    /// the user had come back.
    private static func returns(_ phases: [ScenePhase], seconds: TimeInterval = 1) -> Int {
        var away = TimeAway()
        var count = 0
        for (index, (old, new)) in zip(phases, phases.dropFirst()).enumerated() {
            if away.phaseChanged(from: old, to: new, at: start.addingTimeInterval(Double(index) * seconds)) { count += 1 }
        }
        return count
    }

    @Test func comingBackFromTheBackgroundCounts() {
        #expect(Self.returns([.active, .inactive, .background, .inactive, .active]) == 1)
        #expect(Self.returns([.active, .background, .active]) == 1)
    }

    @Test func controlCenterDoesnt() {
        #expect(Self.returns([.active, .inactive, .active, .inactive, .active]) == 0)
        // Nor does it after a real return.
        #expect(Self.returns([.active, .inactive, .background, .inactive, .active, .inactive, .active]) == 1)
    }

    @Test func launchingDoesnt() {
        #expect(Self.returns([.inactive, .active]) == 0)
        #expect(Self.returns([.background, .inactive, .active], seconds: 120) == 0)
    }

    /// On iPad, using Music beside Caffy leaves it inactive, not in the background.
    @Test func aLongTimeInactiveCounts() {
        #expect(Self.returns([.active, .inactive, .active], seconds: TimeAway.longInterruption) == 1)
        #expect(Self.returns([.active, .inactive, .active], seconds: TimeAway.longInterruption - 1) == 0)
    }
}
