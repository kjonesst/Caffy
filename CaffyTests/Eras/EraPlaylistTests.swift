import Foundation
import Testing
@testable import Caffy

/// Tests for `EraPlaylist`, which orders an era's songs by where they came from.
struct EraPlaylistTests {
    private static func song(_ id: String, _ evidence: SongEvidence, _ score: Double) -> EraSong {
        EraSong(song: Song(id: id, title: id, artist: "Artist"), evidence: evidence, score: score)
    }

    private static func ids(_ songs: [EraSong]) -> [String] { songs.map(\.song.id) }

    /// A near play, observed or seeded-only.
    private static func near(_ id: String, _ score: Double = 1, observed: Bool?, title: String? = nil) -> EraSong {
        EraSong(song: Song(id: id, title: title ?? id, artist: "Artist"), evidence: .nearPlay, score: score, hasObservedPlay: observed)
    }

    @Test func nearPlaysThenAdditionsThenLoosePlays() {
        let playlist = EraPlaylist.build(
            momentSongs: [
                [Self.song("a", .nearPlay, 1), Self.song("b", .nearPlay, 2)],
                [Self.song("c", .loosePlay, 5)]
            ],
            added: [Self.song("d", .libraryAdded, 2), Self.song("e", .libraryAdded, 3)],
            includeLoose: true
        )
        #expect(Self.ids(playlist) == ["b", "a", "e", "d", "c"])
        #expect(playlist.map(\.evidence) == [.nearPlay, .nearPlay, .libraryAdded, .libraryAdded, .loosePlay])
    }

    @Test func nearPlaysAddUpOverMoments() {
        let playlist = EraPlaylist.build(
            momentSongs: [[Self.song("a", .nearPlay, 1)], [Self.song("b", .nearPlay, 1.5)], [Self.song("a", .nearPlay, 1)]],
            added: []
        )
        #expect(Self.ids(playlist) == ["a", "b"])
        #expect(playlist.first?.score == 2)
    }

    @Test func duplicatesKeepTheirStrongestEvidence() {
        let playlist = EraPlaylist.build(
            momentSongs: [[Self.song("a", .loosePlay, 9)], [Self.song("a", .nearPlay, 1)], [Self.song("b", .loosePlay, 9)]],
            added: [Self.song("a", .libraryAdded, 5), Self.song("b", .libraryAdded, 1)],
            includeLoose: true
        )
        #expect(Self.ids(playlist) == ["a", "b"])
        #expect(playlist.map(\.evidence) == [.nearPlay, .libraryAdded])
    }

    @Test func loosePlaysOnlyWhenTurnedOn() {
        let moments = [[Self.song("a", .nearPlay, 1)], [Self.song("loose", .loosePlay, 3)]]
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: [])) == ["a"])
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: [], includeLoose: true)) == ["a", "loose"])
        #expect(!EraBuildConfig.standard.includeLoosePlaysInEraPlaylist)
    }

    @Test func thereIsNoCap() {
        let moments = (0..<155).map { [Self.song("near\($0)", .nearPlay, 1 + Double($0) / 1_000)] }
        let added = (0..<40).map { Self.song("added\($0)", .libraryAdded, 1) }
        let playlist = EraPlaylist.build(momentSongs: moments, added: added)
        #expect(playlist.count == 195)
        #expect(playlist.prefix(155).allSatisfy { $0.evidence == .nearPlay })
        #expect(playlist.suffix(40).allSatisfy { $0.evidence == .libraryAdded })
    }

    @Test func everySongOfABusyMomentIsKept() {
        let busy = (0..<12).map { Self.song("s\($0)", .nearPlay, Double(12 - $0)) }
        #expect(busy.count > EraBuildConfig.standard.maxSongsPerMoment)
        #expect(Self.ids(EraPlaylist.build(momentSongs: [busy], added: [])) == busy.map(\.song.id))
    }

    @Test func tiesAreBrokenTheSameWayEveryTime() {
        let moments = [[Self.song("b", .nearPlay, 1), Self.song("a", .nearPlay, 1)]]
        let added = [Self.song("y", .libraryAdded, 1), Self.song("x", .libraryAdded, 1)]
        // Near songs tie on title; additions on the song seen first.
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: added)) == ["a", "b", "y", "x"])
    }

    // MARK: - Evidence order

    @Test func songsNearMoreMomentsComeFirst() {
        let moments = [
            [Self.near("strong", 5, observed: true), Self.near("twice", 0.5, observed: false)],
            [Self.near("twice", 0.5, observed: false)]
        ]
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: [])) == ["twice", "strong"])
    }

    @Test func observedSongsComeBeforeSeededOnlyOnes() {
        let moments = [[Self.near("seeded", 5, observed: false), Self.near("observed", 1, observed: true)]]
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: [])) == ["observed", "seeded"])
    }

    @Test func thenScoreThenTitleThenID() {
        let moments = [[
            Self.near("c", 1, observed: true, title: "Same"),
            Self.near("b", 1, observed: true, title: "Same"),
            Self.near("z", 1, observed: true, title: "Alpha"),
            Self.near("high", 2, observed: true, title: "Zulu")
        ]]
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: [])) == ["high", "z", "b", "c"])
    }

    @Test func oneObservedPlayAnywhereMakesASongObserved() {
        let moments = [[Self.near("a", 1, observed: false)], [Self.near("a", 1, observed: true)], [Self.near("b", 1, observed: false)]]
        let evidence = EraPlaylist.nearEvidence(momentSongs: moments)
        #expect(evidence["a"] == EraPlaylist.NearEvidence(moments: 2, hasObservedOrUnknown: true))
        #expect(evidence["b"]?.isSeededOnly == true)
        #expect(evidence["a"]?.isSeededOnly == false)
    }

    @Test func unknownEvidenceIsNeverSeededOnly() {
        // Moments saved before plays were told apart.
        let moments = [[Self.near("old", 1, observed: nil), Self.near("observed", 2, observed: true)]]
        #expect(EraPlaylist.nearEvidence(momentSongs: moments)["old"]?.isSeededOnly == false)
        // So it's never left out, either.
        let playlist = EraPlaylist.build(momentSongs: moments, added: [], returned: ["old"])
        #expect(Self.ids(playlist) == ["observed", "old"])
    }

    // MARK: - Songs that went back to their own era

    @Test func returnedSongsAreLeftOut() {
        let moments = [[Self.near("observed", observed: true), Self.near("favourite", observed: false), Self.near("found", observed: false)]]
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: [])) == ["observed", "favourite", "found"])
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: [], returned: ["favourite"])) == ["observed", "found"])
    }

    @Test func aReturnedSongSeenPlayedNearAMomentIsBack() {
        let moments = [[Self.near("favourite", observed: false)], [Self.near("favourite", observed: true)]]
        #expect(Self.ids(EraPlaylist.build(momentSongs: moments, added: [], returned: ["favourite"])) == ["favourite"])
    }
}
