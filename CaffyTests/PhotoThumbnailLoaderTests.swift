import Photos
import Testing
@testable import Caffy

/// Tests for when `PhotoThumbnailLoader` asks PhotoKit for a photo at all.
struct PhotoThumbnailLoaderTests {
    private static let realID = "9F983DBA-EC35-42B8-8773-B597CF782EDD/L0/001"

    @Test(arguments: [PHAuthorizationStatus.authorized, .limited])
    func realPhotosLoadWithAccess(access: PHAuthorizationStatus) {
        #expect(PhotoThumbnailLoader.canLoad(Self.realID, access: access))
    }

    @Test(arguments: [PHAuthorizationStatus.notDetermined, .denied, .restricted])
    func nothingLoadsWithoutAccess(access: PHAuthorizationStatus) {
        #expect(!PhotoThumbnailLoader.canLoad(Self.realID, access: access))
    }

    @Test func missingAndSamplePhotosNeverLoad() {
        #expect(!PhotoThumbnailLoader.canLoad(nil, access: .authorized))
        #expect(!PhotoThumbnailLoader.canLoad("", access: .authorized))
        #expect(!PhotoThumbnailLoader.canLoad("\(SampleData.idPrefix)m0001-p1", access: .authorized))
    }

    @Test func sizesRoundUpToSharedSteps() {
        // Prints a few pixels apart share one request, and so one cached image.
        #expect(PhotoThumbnailLoader.requestSize(for: CGSize(width: 600, height: 401)) == CGSize(width: 640, height: 448))
        #expect(PhotoThumbnailLoader.requestSize(for: CGSize(width: 630, height: 448)) == CGSize(width: 640, height: 448))
        #expect(PhotoThumbnailLoader.requestSize(for: CGSize(width: 64, height: 64)) == CGSize(width: 64, height: 64))
    }

    @Test func cacheKeysTellSizesApart() {
        let small = PhotoThumbnailLoader.cacheKey(for: Self.realID, requestSize: CGSize(width: 128, height: 128))
        let large = PhotoThumbnailLoader.cacheKey(for: Self.realID, requestSize: CGSize(width: 640, height: 448))
        #expect(small != large)
        #expect(large == "\(Self.realID)|640x448")
    }

    @Test func samplePhotoIDsUseThePrefix() {
        let library = SampleData.library(endingOn: .now, calendar: Scenario().calendar)
        #expect(library.moments.allSatisfy { !PhotoThumbnailLoader.canLoad($0.coverID, access: .authorized) })
    }
}
