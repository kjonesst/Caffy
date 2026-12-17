import Foundation
import SwiftData
import Testing
@testable import Caffy

/// `HistoryBackup` carries plays to a new install without counting any twice.
struct HistoryBackupTests {
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func play(
        _ id: String, at offset: TimeInterval, seeded: Bool = false, estimated: Bool = false
    ) -> HistoryBackup.Play {
        let start = Self.base.addingTimeInterval(offset)
        return .init(
            song: Song(id: id, title: "Title \(id)", artist: "Artist"),
            start: start, end: start.addingTimeInterval(estimated ? 3_600 : 0),
            isEstimated: estimated, isMatchable: true, isSeeded: seeded,
            recordedAt: start.addingTimeInterval(60)
        )
    }

    @Test func newPlaysAreAdded() {
        let merge = HistoryBackup.merge(existing: [play("1", at: 0)], incoming: [play("1", at: 0), play("2", at: 10)])

        #expect(merge.insert.map(\.song.id) == ["2"])
        #expect(merge.unseed.isEmpty)
    }

    @Test func aPlayStartingInTheSameSecondIsTheSamePlay() {
        let merge = HistoryBackup.merge(existing: [play("1", at: 0.2)], incoming: [play("1", at: 0.7)])

        #expect(merge.isEmpty)
    }

    @Test func repeatsInTheBackupAreAddedOnce() {
        let merge = HistoryBackup.merge(existing: [], incoming: [play("1", at: 0), play("1", at: 0)])

        #expect(merge.insert.count == 1)
    }

    @Test func aSeededPlayTheBackupSawHappenBecomesObserved() {
        let merge = HistoryBackup.merge(existing: [play("1", at: 0, seeded: true)], incoming: [play("1", at: 0)])

        #expect(merge.insert.isEmpty)
        #expect(merge.unseed == [play("1", at: 0).key])
    }

    @Test func anObservedPlayIsNeverMadeSeeded() {
        let merge = HistoryBackup.merge(existing: [play("1", at: 0)], incoming: [play("1", at: 0, seeded: true)])

        #expect(merge.isEmpty)
    }

    @Test func observedCountsAndSpanLeaveOutSeededPlays() throws {
        let backup = HistoryBackup(
            installID: "a", createdAt: Self.base, recordingSince: Self.base,
            plays: [play("old", at: -1_000_000, seeded: true), play("1", at: 0), play("2", at: 500)]
        )

        #expect(backup.observedPlays == 2)
        let span = try #require(backup.observedSpan)
        #expect(span.start == Self.base)
        #expect(span.duration == 500)
    }

    @Test func survivesEncoding() throws {
        let backup = HistoryBackup(
            installID: "a", createdAt: Self.base, recordingSince: nil,
            plays: [play("1", at: 0, estimated: true)]
        )

        let decoded = try JSONDecoder().decode(HistoryBackup.self, from: JSONEncoder().encode(backup))

        #expect(decoded == backup)
    }

    @Test func aPlayRoundTripsThroughRecordedPlay() {
        let original = play("1", at: 0, seeded: true, estimated: true)

        #expect(HistoryBackup.Play(original.recorded) == original)
    }
}

/// `ProfileStats` works out the profile's ticket.
struct ProfileStatsTests {
    private static let since = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func soundtrackShareCountsOnlyMomentsSinceRecordingBegan() throws {
        let stats = ProfileStats(
            observedPlays: 10, recordingSince: Self.since,
            moments: [
                .init(date: Self.since.addingTimeInterval(-86_400), hasNearSongs: false),
                .init(date: Self.since.addingTimeInterval(86_400), hasNearSongs: true),
                .init(date: Self.since.addingTimeInterval(2 * 86_400), hasNearSongs: true),
                .init(date: Self.since.addingTimeInterval(3 * 86_400), hasNearSongs: false),
                .init(date: Self.since.addingTimeInterval(4 * 86_400), hasNearSongs: true)
            ],
            eraKinds: [.home, .trip, .trip], placeNames: ["Hobart", "Lisbon"], countries: ["Australia"]
        )

        #expect(try #require(stats.soundtrackShare) == 0.75)
        #expect(stats.eras == 3)
        #expect(stats.trips == 2)
        #expect(stats.places == 2)
        #expect(stats.countries == 1)
    }

    @Test func noShareBeforeRecordingOrWithoutMoments() {
        let notRecording = ProfileStats(
            observedPlays: 0, recordingSince: nil, moments: [.init(date: Self.since, hasNearSongs: true)],
            eraKinds: [], placeNames: [], countries: nil
        )
        let noMoments = ProfileStats(
            observedPlays: 0, recordingSince: Self.since, moments: [], eraKinds: [], placeNames: [], countries: nil
        )

        #expect(notRecording.soundtrackShare == nil)
        #expect(noMoments.soundtrackShare == nil)
        #expect(noMoments.countries == nil)
    }

    @Test func placesNotNamedYetAreUnknownRatherThanNone() {
        let unnamed = ProfileStats(
            observedPlays: 0, recordingSince: nil, moments: [], eraKinds: [], placeNames: nil, countries: nil
        )

        #expect(unnamed.places == nil)
        #expect(unnamed.countries == nil)
    }
}
