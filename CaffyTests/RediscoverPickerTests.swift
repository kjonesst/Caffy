import Foundation
import Testing
@testable import Caffy

extension SplitMix64: @retroactive RandomNumberGenerator {}

/// `RediscoverPicker` chooses the era Rediscover jumps to.
struct RediscoverPickerTests {
    private typealias Candidate = RediscoverPicker.Candidate

    private func picks(
        _ candidates: [Candidate], excluding last: String? = nil, times: Int = 2_000
    ) -> [String: Int] {
        var generator = SplitMix64(seed: 42)
        var counts: [String: Int] = [:]
        for _ in 0..<times {
            if let id = RediscoverPicker.pick(from: candidates, excluding: last, using: &generator) {
                counts[id, default: 0] += 1
            }
        }
        return counts
    }

    @Test func neverPicksTheCurrentEraOrTheLastPick() {
        let counts = picks([
            Candidate(id: "now", isCurrent: true, openCount: 9),
            Candidate(id: "last", isCurrent: false, openCount: 9),
            Candidate(id: "a", isCurrent: false, openCount: 0),
            Candidate(id: "b", isCurrent: false, openCount: 0)
        ], excluding: "last")

        #expect(Set(counts.keys) == ["a", "b"])
    }

    @Test func nothingToPickWithOnlyTheCurrentEra() {
        var generator = SplitMix64(seed: 1)

        let picked = RediscoverPicker.pick(
            from: [Candidate(id: "now", isCurrent: true, openCount: 0)], excluding: nil, using: &generator
        )

        #expect(picked == nil)
    }

    @Test func erasOpenedMoreComeUpMoreButEveryEraCanComeUp() throws {
        let counts = picks([
            Candidate(id: "favourite", isCurrent: false, openCount: 10),
            Candidate(id: "never", isCurrent: false, openCount: 0)
        ])

        let favourite = try #require(counts["favourite"])
        let never = try #require(counts["never"])
        // Weights 4 and 1: about 80% and 20%.
        #expect(favourite > never * 3)
        #expect(never > 200)
    }

    @Test func weightsAreCapped() {
        #expect(RediscoverPicker.weight(openCount: 0) == 1)
        #expect(RediscoverPicker.weight(openCount: 2) == 3)
        #expect(RediscoverPicker.weight(openCount: 50) == 4)
    }
}
