import Foundation
import Observation

/// How often each era (by id) has been opened, kept on the device and never
/// sent anywhere. Rediscover and "on this day" lean toward the eras the user
/// opens most.
enum EraVisits {
    private static let key = "eraOpenCounts"

    /// Counts one more opening of `eraID`.
    static func noteOpened(_ eraID: String?) {
        guard let eraID else { return }
        var counts = self.counts()
        counts[eraID, default: 0] += 1
        UserDefaults.standard.set(counts, forKey: key)
    }

    /// Openings by era id. Eras never opened aren't listed.
    static func counts() -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
    }
}

/// Picks the era Rediscover jumps to.
///
/// Never the era the user is living through now (it's at the top of Home
/// already), and never the one it picked last time. Eras the user opens
/// more are more likely, but every era has a chance.
nonisolated enum RediscoverPicker {
    struct Candidate: Equatable, Sendable {
        let id: String
        let isCurrent: Bool
        let openCount: Int
    }

    /// The chosen era's id, or `nil` when there's nothing else to go to.
    static func pick<G: RandomNumberGenerator>(
        from candidates: [Candidate],
        excluding lastPicked: String?,
        using generator: inout G
    ) -> String? {
        let choices = candidates.filter { !$0.isCurrent && $0.id != lastPicked }
        let weights = choices.map { weight(openCount: $0.openCount) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        var roll = Int.random(in: 0..<total, using: &generator)
        for (choice, weight) in zip(choices, weights) {
            if roll < weight { return choice.id }
            roll -= weight
        }
        return choices.last?.id
    }

    /// An era opened often is likelier, up to four times as likely as one
    /// never opened, so the rest still come up.
    static func weight(openCount: Int) -> Int {
        1 + min(max(openCount, 0), 3)
    }
}

/// Asks Home to scroll to a rediscovered era. Shared from `ContentView`, so
/// the Library's end card can ask too (it switches to Home first).
@Observable
final class Rediscovery {
    /// A jump Home hasn't made yet. A new value each time, so picking the
    /// same era twice in a row would still scroll.
    struct Request: Equatable {
        let id = UUID()
        let eraID: String
    }

    private(set) var request: Request?
    /// The era picked last, so the next pick is a different one.
    private var lastPicked: String?

    /// Picks an era and asks Home to show it. Returns whether one was found.
    @discardableResult
    func rediscover(among eras: [Era]) -> Bool {
        let counts = EraVisits.counts()
        let candidates = eras.compactMap { era -> RediscoverPicker.Candidate? in
            guard era.isLive, let id = era.eraID else { return nil }
            return .init(id: id, isCurrent: era.isCurrent, openCount: counts[id] ?? 0)
        }
        var generator = SystemRandomNumberGenerator()
        guard let id = RediscoverPicker.pick(from: candidates, excluding: lastPicked, using: &generator) else {
            return false
        }
        lastPicked = id
        request = Request(eraID: id)
        return true
    }

    /// Whether there's anywhere for Rediscover to go.
    static func canRediscover(among eras: [Era]) -> Bool {
        eras.contains { $0.isLive && !$0.isCurrent && $0.eraID != nil }
    }

    /// Called by Home once it has scrolled.
    func finished(_ request: Request) {
        if self.request == request { self.request = nil }
    }
}
