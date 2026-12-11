import Foundation
import Testing
@testable import Caffy

/// Tests for `SeededSongHomes`, which sends seeded-only songs back to the
/// era they were added in.
struct SeededSongHomesTests {
    private typealias Fate = SeededSongHomes.Fate

    private static func day(_ days: Double) -> Date {
        Date(timeIntervalSinceReferenceDate: days * 24 * 60 * 60)
    }

    private static func draft(_ id: String, from start: Double, to end: Double?) -> EraDraft {
        EraDraft(
            id: id, kind: .home, momentIDs: ["\(id)-m"], start: day(start), end: end.map(day),
            centre: nil, startReason: .firstMoment
        )
    }

    private static let old = draft("old", from: 100, to: 150)
    /// The era the user is living through now.
    private static let new = draft("new", from: 400, to: nil)
    private static let now = day(460)
    private static let playedOn: Double = 450

    private static func song(_ id: String) -> Song { Song(id: id, title: id, artist: "Artist") }

    private static func near(_ id: String, observed: Bool? = false) -> EraSong {
        EraSong(song: song(id), evidence: .nearPlay, score: 1, hasObservedPlay: observed)
    }

    private static func play(_ id: String, on date: Double, seeded: Bool = true) -> ListeningEvent {
        ListeningEvent(song: song(id), interval: DateInterval(start: day(date), duration: 0), isSeeded: seeded)
    }

    private static func added(_ id: String, on date: Double?, copy: UInt64 = 1) -> LibrarySongSnapshot {
        LibrarySongSnapshot(persistentID: copy, catalogID: id, title: id, artist: "Artist", dateAdded: date.map(day))
    }

    /// What happens to "x", played near a moment of the new era on day 450.
    private static func fate(
        near song: EraSong = near("x"),
        plays: [ListeningEvent] = [play("x", on: playedOn)],
        library: [LibrarySongSnapshot],
        additions: [String: Set<String>] = ["old": ["x"]]
    ) -> Fate? {
        SeededSongHomes.fates(
            for: [old, new], matches: ["new-m": [song]], plays: plays, library: library, added: additions, now: now
        )["new"]?["x"]
    }

    // MARK: - The rule

    @Test func anOldFavouriteGoesBackToTheEraItWasAddedIn() {
        #expect(Self.fate(library: [Self.added("x", on: 120)]) == .returned(to: "old"))
    }

    @Test func aDiscoveryStays() {
        #expect(Self.fate(library: [Self.added("x", on: 420)]) == .discovered)
        // Ninety days is the limit.
        #expect(Self.fate(library: [Self.added("x", on: Self.playedOn - 90)]) == .discovered)
        #expect(Self.fate(library: [Self.added("x", on: Self.playedOn - 91)]) == .returned(to: "old"))
    }

    @Test func aSongAddedAfterItWasPlayedStays() {
        #expect(Self.fate(library: [Self.added("x", on: 455)]) == .discovered)
    }

    @Test func aSongAddedInThisEraStays() {
        let additions: [String: Set<String>] = ["old": ["x"], "new": ["x"]]
        #expect(Self.fate(library: [Self.added("x", on: 120)], additions: additions) == .addedInEra)
    }

    @Test func aSongSeenPlayedInThisEraStays() {
        let library = [Self.added("x", on: 120)]
        let seeded = Self.play("x", on: Self.playedOn)
        #expect(Self.fate(plays: [seeded, Self.play("x", on: 455, seeded: false)], library: library) == .playedInEra)
        // An observed play in another era says nothing about this one.
        #expect(Self.fate(plays: [seeded, Self.play("x", on: 130, seeded: false)], library: library) == .returned(to: "old"))
    }

    @Test func aSongNoOtherEraHasStays() {
        #expect(Self.fate(library: [Self.added("x", on: 120)], additions: ["old": ["y"]]) == .noHome)
    }

    @Test func unknownDatesStay() {
        #expect(Self.fate(library: [Self.added("x", on: nil)]) == .unknownDate)
        #expect(Self.fate(library: []) == .unknownDate)
        // A moment says it was played, but the play itself is gone.
        #expect(Self.fate(plays: [], library: [Self.added("x", on: 120)]) == .unknownDate)
    }

    // MARK: - Details

    @Test func onlySeededOnlySongsAreJudged() {
        let library = [Self.added("x", on: 120)]
        #expect(Self.fate(near: Self.near("x", observed: true), library: library) == nil)
        #expect(Self.fate(near: Self.near("x", observed: nil), library: library) == nil)
    }

    @Test func theFirstOfTwoCopiesSaysWhenItWasFound() {
        let library = [Self.added("x", on: 440, copy: 1), Self.added("x", on: 120, copy: 2)]
        #expect(Self.fate(library: library) == .returned(to: "old"))
    }

    @Test func pastErasFollowTheSameRule() {
        let middle = Self.draft("middle", from: 250, to: 300)
        let fates = SeededSongHomes.fates(
            for: [Self.old, middle, Self.new], matches: ["middle-m": [Self.near("x")]],
            plays: [Self.play("x", on: 280)], library: [Self.added("x", on: 120)],
            added: ["old": ["x"]], now: Self.now
        )
        #expect(fates["middle"] == ["x": .returned(to: "old")])
    }

    @Test func aReturnedSongIsNeverLeftOutOfItsHome() {
        // Seeded twice (two library ids), near moments of both eras.
        let fates = SeededSongHomes.fates(
            for: [Self.old, Self.new], matches: ["old-m": [Self.near("x")], "new-m": [Self.near("x")]],
            plays: [Self.play("x", on: 140), Self.play("x", on: Self.playedOn)], library: [Self.added("x", on: 10)],
            added: ["old": ["x"]], now: Self.now
        )
        #expect(fates["new"] == ["x": .returned(to: "old")])
        #expect(fates["old"] == ["x": .addedInEra])
        #expect(SeededSongHomes.returned(fates) == ["new": ["x"], "old": []])
    }
}
