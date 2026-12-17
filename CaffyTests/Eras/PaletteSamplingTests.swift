import Foundation
import Testing
@testable import Caffy

/// How `PaletteBuilder` reads cover photos (a few at a time, each once), and
/// the thumbnail cache `PhotoKitColorSampler` keeps between syncs.
struct PaletteSamplingTests {
    /// Hands back `base`'s images after a short wait, and counts reads.
    private actor CountingSampler: ColorSampler {
        let base: SampleColorSampler
        private(set) var reads: [String] = []
        private(set) var inFlight = 0
        private(set) var mostInFlight = 0

        init(_ base: SampleColorSampler) {
            self.base = base
        }

        func pixels(ofPhoto id: String) async -> RGBAImage? {
            reads.append(id)
            inFlight += 1
            mostInFlight = max(mostInFlight, inFlight)
            try? await Task.sleep(for: .milliseconds(2))
            inFlight -= 1
            return await base.pixels(ofPhoto: id)
        }
    }

    /// Two trips and three stretches at home, each photo one of a few colours.
    private static let scenario = Scenario()
        .live(at: .sydney, days: 40)
        .trip(to: .melbourne, nights: 3)
        .live(at: .sydney, days: 30)
        .trip(to: .melbourne, nights: 2)
        .live(at: .sydney, days: 30)

    private static func sampler() -> SampleColorSampler {
        let colours: [UInt32] = [0x2E7D32, 0x1565C0, 0xC62828, 0xF9A825, 0x6A1B9A]
        var byPhoto: [String: UInt32] = [:]
        for (index, moment) in scenario.moments.enumerated() {
            byPhoto[moment.coverID] = colours[(index / 7) % colours.count]
        }
        return SampleColorSampler(colors: byPhoto)
    }

    private static func drafts() -> [EraDraft] {
        let home = HomeInference.infer(scenario.moments, calendar: scenario.calendar)
        return EraSegmenter.segment(scenario.moments, home: home, now: scenario.now, calendar: scenario.calendar)
    }

    @Test func readingAFewAtOnceGivesTheSamePalettes() async {
        let drafts = Self.drafts()
        #expect(drafts.count > 2)

        let oneAtATime = await PaletteBuilder.palettes(
            for: drafts, moments: Self.scenario.moments, sampler: Self.sampler(), maxConcurrentReads: 1
        )
        let counting = CountingSampler(Self.sampler())
        let together = await PaletteBuilder.palettes(
            for: drafts, moments: Self.scenario.moments, sampler: counting, maxConcurrentReads: 6
        )

        #expect(together == oneAtATime)
        let reads = await counting.reads
        #expect(Set(reads).count == reads.count, "each cover is read once")
        let most = await counting.mostInFlight
        #expect(most > 1 && most <= 6)
    }

    @Test func thumbnailsAreKeptPerPhotoVersionAndSize() async {
        let cache = ThumbnailCache()
        let image = SampleImages.solid(0x2E7D32)
        let taken = Date(timeIntervalSinceReferenceDate: 1_000)
        let key = ThumbnailCache.key(id: "photo", modified: taken, side: 32)
        await cache.store(image, for: key)

        #expect(await cache.image(for: key) != nil)
        // Edited since: a different key, so it's read again.
        #expect(await cache.image(for: ThumbnailCache.key(id: "photo", modified: taken.addingTimeInterval(60), side: 32)) == nil)
        #expect(await cache.image(for: ThumbnailCache.key(id: "photo", modified: taken, side: 64)) == nil)
    }

    @Test func aFullThumbnailCacheStartsAgain() async {
        let cache = ThumbnailCache(limit: 3)
        for index in 0..<3 {
            await cache.store(SampleImages.solid(0x2E7D32), for: "\(index)")
        }
        #expect(await cache.count == 3)
        await cache.store(SampleImages.solid(0x2E7D32), for: "3")
        #expect(await cache.count == 1)
        #expect(await cache.image(for: "3") != nil)
    }
}
