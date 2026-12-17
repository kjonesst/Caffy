import Photos
import Testing
import UIKit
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

    /// The cache's limit is in bytes, so a photo that cost nothing would
    /// never be dropped.
    @Test func photosCostTheMemoryTheyTake() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let size = CGSize(width: 640, height: 448)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        #expect(PhotoThumbnailLoader.cost(of: image) >= 640 * 448 * 4)
    }

    // MARK: - Near the screen

    /// A card 1,000 points tall, on a screen 800 tall.
    private static func isNear(cardTopAt top: CGFloat) -> Bool {
        PhotosNearScreen.isNear(size: CGSize(width: 350, height: 1_000), visible: CGRect(x: 0, y: -top, width: 350, height: 800))
    }

    @Test func cardsLoadPhotosWithinAScreenOfTheScreen() {
        #expect(Self.isNear(cardTopAt: 0))
        // Coming up from below, and gone off the top.
        #expect(Self.isNear(cardTopAt: 1_599))
        #expect(!Self.isNear(cardTopAt: 1_601))
        #expect(Self.isNear(cardTopAt: -1_799))
        #expect(!Self.isNear(cardTopAt: -1_801))
        // With a smaller margin, as the listen button's outline has.
        let card = CGSize(width: 350, height: 1_000)
        #expect(PhotosNearScreen.isNear(size: card, visible: CGRect(x: 0, y: -879, width: 350, height: 800), margin: 0.1))
        #expect(!PhotosNearScreen.isNear(size: card, visible: CGRect(x: 0, y: -881, width: 350, height: 800), margin: 0.1))
        // Not in a scroll view.
        #expect(PhotosNearScreen.isNear(size: CGSize(width: 350, height: 1_000), visible: nil))
    }

    @Test func samplePhotoIDsUseThePrefix() {
        let library = SampleData.library(endingOn: .now, calendar: Scenario().calendar)
        #expect(library.moments.allSatisfy { !PhotoThumbnailLoader.canLoad($0.coverID, access: .authorized) })
    }
}
