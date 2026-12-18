import Foundation
import Testing
@testable import Caffy

/// The launch splash plays `RecordSleeveLaunch.json`: marker "play" for the
/// animation, "still" for the finished icon shown with Reduce Motion.
@MainActor
struct RecordSleeveLaunchTests {
    @Test func theAnimationHasItsMarkers() {
        let markers = Set(CaffyRecordLaunch.markerNames)
        #expect(!markers.isEmpty, "RecordSleeveLaunch.json is missing or won't load")
        #expect(markers.contains(CaffyRecordLaunch.playMarker))
        #expect(markers.contains(CaffyRecordLaunch.stillMarker))
    }

    @Test func theWordmarkPopsInBeforeTheHandOver() {
        #expect(CaffyRecordLaunch.wordmarkAt < CaffyRecordLaunch.handOffAt)
        // The design system keeps the record sequence under 1.5 seconds.
        #expect(CaffyRecordLaunch.handOffAt < 1.5)
    }
}
