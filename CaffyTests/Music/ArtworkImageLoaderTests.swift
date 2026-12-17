import Foundation
import Testing
import UIKit
@testable import Caffy

/// Tests for `ArtworkImageLoader`'s shrinking and cache keys. No network.
struct ArtworkImageLoaderTests {
    /// A plain PNG, as cover art arrives from Apple Music (300 × 300).
    private static func png(width: Int, height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try #require(image.pngData())
    }

    @Test func coversShrinkToTheDrawnSize() throws {
        let image = try #require(ArtworkImageLoader.downsample(try Self.png(width: 300, height: 300), maxPixelSide: 126))
        #expect(image.cgImage?.width == 126)
        #expect(image.cgImage?.height == 126)
    }

    @Test func theLongerSideSetsTheSize() throws {
        let image = try #require(ArtworkImageLoader.downsample(try Self.png(width: 400, height: 200), maxPixelSide: 100))
        #expect(image.cgImage?.width == 100)
        #expect(image.cgImage?.height == 50)
    }

    @Test func notAnImageGivesNothing() {
        #expect(ArtworkImageLoader.downsample(Data("not an image".utf8), maxPixelSide: 126) == nil)
        #expect(ArtworkImageLoader.downsample(Data(), maxPixelSide: 126) == nil)
    }

    @Test func cacheKeysTellSizesApart() throws {
        let url = try #require(URL(string: "https://is1-ssl.mzstatic.com/image/thumb/example/300x300bb.jpg"))
        #expect(ArtworkImageLoader.cacheKey(for: url, pixelSide: 126) != ArtworkImageLoader.cacheKey(for: url, pixelSide: 84))
    }
}
