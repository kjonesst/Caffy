import Foundation
import Testing
@testable import Caffy

/// `CoverWalkthrough` acts out setting a playlist's cover, one marker of
/// `CoverWalkthrough.json` per step.
@MainActor
struct CoverWalkthroughTests {
    @Test func theAnimationHasEveryStepsMarkers() {
        let markers = Set(CoverWalkthrough.markerNames)
        #expect(!markers.isEmpty, "CoverWalkthrough.json is missing or won't load")
        for isInAlbum in [true, false] {
            for step in CoverWalkthrough.steps(isInAlbum: isInAlbum) {
                #expect(markers.contains(step.marker), "No marker \(step.marker)")
                #expect(markers.contains(step.stillMarker), "No still frame \(step.stillMarker)")
            }
        }
    }

    @Test func bothWaysHaveFourSteps() {
        #expect(CoverWalkthrough.steps(isInAlbum: true).map(\.marker) == ["step1", "step2", "step3", "step4"])
        #expect(CoverWalkthrough.steps(isInAlbum: false).map(\.marker) == ["step1", "step2", "noAlbum", "step4Choose"])
    }

    @Test func voiceOverStillGetsTheStepsInWords() {
        #expect(CoverGuideSheet.writtenSteps(isInAlbum: true).count == 4)
        #expect(CoverGuideSheet.writtenSteps(isInAlbum: false).count == 3)
        #expect(CoverGuideSheet.writtenSteps(isInAlbum: true).last?.contains(PhotoKitCoverAlbum.title) == true)
    }
}
