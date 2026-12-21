import CoreGraphics
import Testing
@testable import Caffy

/// `CaffyBloomWordmark` plays `CaffyBloom.json`: marker "play" for the
/// animation, "still" for the wordmark at rest, shown with Reduce Motion.
@MainActor
struct CaffyBloomWordmarkTests {
    @Test func theAnimationHasItsMarkers() {
        let markers = Set(CaffyBloomWordmark.markerNames)
        #expect(!markers.isEmpty, "CaffyBloom.json is missing or won't load")
        #expect(markers.contains(CaffyBloomWordmark.playMarker))
        #expect(markers.contains(CaffyBloomWordmark.stillMarker))
    }

    @Test func theViewKnowsTheCompsSize() {
        // The view lines the comp up with the text from these numbers, so
        // they must match tools/caffy-bloom/generate.py's output.
        #expect(CaffyBloomWordmark.loadedCompSize == CaffyBloomWordmark.compSize)
    }
}
