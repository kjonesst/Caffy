import Foundation
import Testing
@testable import Caffy

/// `PlaylistSync` decides what to write to the library, and writes only that.
struct PlaylistSyncTests {
    private let publisher = FakePlaylistPublisher()
    private var sync: PlaylistSync { PlaylistSync(publisher: publisher) }
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let later = Date(timeIntervalSinceReferenceDate: 800_100_000)

    private func publish(_ ids: [String], name: String = "Spring", link: PlaylistLink?, at date: Date? = nil) async throws -> PlaylistPublishOutcome {
        try await sync.publish(name: name, description: nil, songIDs: ids, link: link, now: date ?? now)
    }

    @Test func createsAPlaylistWhenThereIsNoLink() async throws {
        let outcome = try await publish(["1", "2"], link: nil)

        guard case .created(let link) = outcome else { Issue.record("Expected created, got \(outcome)"); return }
        #expect(link.name == "Spring")
        #expect(link.songIDs == ["1", "2"])
        #expect(link.url != nil)
        #expect(link.publishedAt == now)
        #expect(await publisher.writes == [.create(name: "Spring", catalogIDs: ["1", "2"])])
    }

    @Test func makesNoPlaylistWithoutSongs() async throws {
        let outcome = try await publish([], link: nil)

        #expect(outcome == .nothingToPublish)
        #expect(await publisher.calls.isEmpty)
    }

    @Test func writesNothingWhenNothingChanged() async throws {
        let link = try #require(try await publish(["1", "2"], link: nil).link)

        let outcome = try await publish(["1", "2"], link: link, at: later)

        #expect(outcome == .unchanged(link))
        #expect(await publisher.writes.count == 1)
    }

    @Test func replacesTracksWhenSongsChange() async throws {
        let link = try #require(try await publish(["1", "2"], link: nil).link)

        let outcome = try await publish(["2", "3", "1"], link: link, at: later)

        guard case .updated(let updated, let renamed, let replaced) = outcome else { Issue.record("Expected updated, got \(outcome)"); return }
        #expect(!renamed && replaced)
        #expect(updated.songIDs == ["2", "3", "1"])
        #expect(updated.playlistID == link.playlistID)
        #expect(updated.publishedAt == later)
        #expect(await publisher.writes.last == .replaceTracks(id: link.playlistID, catalogIDs: ["2", "3", "1"]))
    }

    @Test func aNewOrderAloneCountsAsAChange() async throws {
        let link = try #require(try await publish(["1", "2"], link: nil).link)

        let outcome = try await publish(["2", "1"], link: link)

        #expect(outcome.link?.songIDs == ["2", "1"])
    }

    @Test func renamesWithoutTouchingTracks() async throws {
        let link = try #require(try await publish(["1"], link: nil).link)

        let outcome = try await publish(["1"], name: "Spring at home", link: link)

        guard case .updated(let updated, let renamed, let replaced) = outcome else { Issue.record("Expected updated, got \(outcome)"); return }
        #expect(renamed && !replaced)
        #expect(updated.name == "Spring at home")
        #expect(await publisher.writes.last == .rename(id: link.playlistID, name: "Spring at home"))
    }

    @Test func renamesAndReplacesTogether() async throws {
        let link = try #require(try await publish(["1"], link: nil).link)

        let outcome = try await publish(["1", "2"], name: "Spring at home", link: link)

        guard case .updated(_, let renamed, let replaced) = outcome else { Issue.record("Expected updated, got \(outcome)"); return }
        #expect(renamed && replaced)
        #expect(await publisher.writes.count == 3)
    }

    @Test func aDeletedPlaylistIsReportedNotMadeAgain() async throws {
        let link = try #require(try await publish(["1"], link: nil).link)
        await publisher.delete(link.playlistID)

        let outcome = try await publish(["1", "2"], link: link)

        #expect(outcome == .missing(link))
        #expect(outcome.link == nil)
        #expect(await publisher.writes.count == 1)
    }

    @Test func aLinkedPlaylistCanBeEmptied() async throws {
        let link = try #require(try await publish(["1"], link: nil).link)

        let outcome = try await publish([], link: link)

        #expect(outcome.link?.songIDs == [])
        #expect(await publisher.writes.last == .replaceTracks(id: link.playlistID, catalogIDs: []))
    }

    // MARK: - Edits the user made in Apple Music

    @Test func findsTheSongsTheUserAdded() async throws {
        let link = try #require(try await publish(["1", "2"], link: nil).link)
        await publisher.userSetTracks(of: link.playlistID, to: ["9", "1", "2", "8"])
        let playlist = try #require(await publisher.playlists[link.playlistID])

        #expect(PlaylistSync.addedByUser(playlist, since: link).map(\.title) == ["Title 9", "Title 8"])
    }

    @Test func removingOrReorderingAddsNothing() async throws {
        let link = try #require(try await publish(["1", "2", "3"], link: nil).link)
        await publisher.userSetTracks(of: link.playlistID, to: ["3", "1"])
        let playlist = try #require(await publisher.playlists[link.playlistID])

        #expect(PlaylistSync.addedByUser(playlist, since: link).isEmpty)
    }

    @Test func aSongAddedASecondTimeCountsOnce() async throws {
        let link = try #require(try await publish(["1", "2"], link: nil).link)
        await publisher.userSetTracks(of: link.playlistID, to: ["1", "2", "1"])
        let playlist = try #require(await publisher.playlists[link.playlistID])

        #expect(PlaylistSync.addedByUser(playlist, since: link).map(\.title) == ["Title 1"])
    }

    /// Without a record of Caffy's own tracks there's nothing to compare
    /// with, so nothing is reported rather than every song.
    @Test func noRecordMeansNoAdditions() async throws {
        var link = try #require(try await publish(["1"], link: nil).link)
        link.trackKeys = nil
        await publisher.userSetTracks(of: link.playlistID, to: ["1", "9"])
        let playlist = try #require(await publisher.playlists[link.playlistID])

        #expect(PlaylistSync.addedByUser(playlist, since: link).isEmpty)
    }

    @Test func aPublishRecordsTheTracksItWrote() async throws {
        let link = try #require(try await publish(["1", "2"], link: nil).link)

        #expect(link.trackKeys == ["Title 1\u{1F}Artist 1", "Title 2\u{1F}Artist 2"])
    }

    @Test func songsTheUserAddedAreKept() async throws {
        let link = try #require(try await publish(["1", "2"], link: nil).link)
        await publisher.userSetTracks(of: link.playlistID, to: ["1", "2", "9"])

        let outcome = try await publish(["1", "2", "3"], link: link, at: later)

        #expect(outcome == .userEdited(link))
        #expect(outcome.link == link)
        #expect(await publisher.writes.count == 1)
        #expect(await publisher.playlists[link.playlistID]?.trackKeys.last == "Title 9\u{1F}Artist 9")
    }

    @Test func songsTheUserRemovedStayRemoved() async throws {
        let link = try #require(try await publish(["1", "2", "3"], link: nil).link)
        await publisher.userSetTracks(of: link.playlistID, to: ["1", "3"])

        let outcome = try await publish(["1", "2", "3", "4"], link: link)

        #expect(outcome == .userEdited(link))
        #expect(await publisher.playlists[link.playlistID]?.tracks.count == 2)
    }

    @Test func theUsersOrderIsKept() async throws {
        let link = try #require(try await publish(["1", "2"], link: nil).link)
        await publisher.userSetTracks(of: link.playlistID, to: ["2", "1"])

        let outcome = try await publish(["1", "2", "3"], link: link)

        #expect(outcome == .userEdited(link))
        #expect(await publisher.writes.count == 1)
    }

    @Test func aNameTheUserChoseIsKept() async throws {
        let link = try #require(try await publish(["1"], link: nil).link)
        await publisher.userRename(link.playlistID, to: "Road trip")

        let outcome = try await publish(["1"], name: "Spring at home", link: link)

        #expect(outcome == .userEdited(link))
        #expect(await publisher.playlists[link.playlistID]?.name == "Road trip")
        #expect(await publisher.writes.count == 1)
    }

    @Test func caffysOwnUpdatesDontLookLikeUserEdits() async throws {
        let first = try #require(try await publish(["1"], link: nil).link)
        let second = try #require(try await publish(["1", "2"], name: "Spring at home", link: first).link)

        let outcome = try await publish(["1", "2", "3"], name: "Spring at home", link: second)

        guard case .updated(let updated, _, let replaced) = outcome else { Issue.record("Expected updated, got \(outcome)"); return }
        #expect(replaced)
        #expect(updated.trackKeys?.count == 3)
    }

    /// Playlists published before tracks were recorded can't be checked, so
    /// they're updated as before, and recorded from then on.
    @Test func anOlderLinkUpdatesOnceThenIsChecked() async throws {
        var link = try #require(try await publish(["1"], link: nil).link)
        link.trackKeys = nil

        let updated = try #require(try await publish(["1", "2"], link: link).link)
        #expect(updated.trackKeys?.count == 2)

        await publisher.userSetTracks(of: link.playlistID, to: ["1", "2", "9"])
        #expect(try await publish(["1", "2", "3"], link: updated) == .userEdited(updated))
    }

    /// Apple Music can report a new playlist before its tracks have synced.
    /// That mustn't be recorded, or the full playlist would later look like
    /// the user adding every song.
    @Test func tracksReportedLateAreNotRecorded() async throws {
        await publisher.reportTracksLate(true)
        let link = try #require(try await publish(["1", "2"], link: nil).link)
        #expect(link.trackKeys == nil)

        await publisher.reportTracksLate(false)
        let outcome = try await publish(["1", "2", "3"], link: link)

        guard case .updated(let updated, _, let replaced) = outcome else { Issue.record("Expected updated, got \(outcome)"); return }
        #expect(replaced)
        #expect(updated.trackKeys?.count == 3)
    }
}
