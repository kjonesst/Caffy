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

    @Test func theRecordSequenceStaysShort() {
        // The design system keeps the record sequence under 1.5 seconds.
        #expect(CaffyRecordLaunch.recordEndsAt < 1.5)
    }

    @Test func theWordmarkRestsBeforeTheHandOver() {
        // The pebbles land while the record spins, and every letter has
        // stopped hopping by the time the wordmark glides to the heading.
        #expect(CaffyRecordLaunch.wordmarkAt < CaffyRecordLaunch.recordEndsAt)
        let bloomEnds = CaffyRecordLaunch.wordmarkAt
            + CaffyBloomWordmark.duration / CaffyRecordLaunch.bloomSpeed
        #expect(bloomEnds <= CaffyRecordLaunch.handOffAt + 0.001)
        #expect(CaffyRecordLaunch.recordEndsAt <= CaffyRecordLaunch.handOffAt)
        // The whole launch, to the glide, stays under two and a half seconds.
        #expect(CaffyRecordLaunch.leadIn + CaffyRecordLaunch.handOffAt < 2.5)
    }
}
