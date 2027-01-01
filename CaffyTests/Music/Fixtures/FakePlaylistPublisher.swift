import Foundation
@testable import Caffy

/// An Apple Music library of playlists, kept in memory. Records every call,
/// so tests can check what was written and that nothing else was.
actor FakePlaylistPublisher: PlaylistPublishing {
    enum Call: Equatable {
        case create(name: String, catalogIDs: [String])
        /// One playlist read with its songs, whether or not it was found first.
        case fetch(id: String)
        case find(ids: [String])
        case replaceTracks(id: String, catalogIDs: [String])
        case rename(id: String, name: String)
    }

    private(set) var calls: [Call] = []
    private(set) var playlists: [String: PublishedPlaylist] = [:]
    private var nextID = 1

    /// The calls that changed the library (everything but reads).
    var writes: [Call] {
        calls.filter {
            switch $0 {
            case .fetch, .find: false
            case .create, .replaceTracks, .rename: true
            }
        }
    }

    /// When on, writes report the playlist without its tracks, as Apple
    /// Music can while Sync Library is still catching up. The tracks are
    /// still saved, so a later fetch sees them.
    private var reportsTracksLate = false

    /// Removes a playlist, as if the user deleted it in Apple Music.
    func delete(_ id: String) {
        playlists[id] = nil
    }

    /// Sets a playlist's tracks, as if the user edited it in Apple Music.
    func userSetTracks(of id: String, to catalogIDs: [String]) {
        playlists[id]?.tracks = Self.tracks(catalogIDs)
    }

    /// Renames a playlist, as if the user did it in Apple Music.
    func userRename(_ id: String, to name: String) {
        playlists[id]?.name = name
    }

    func reportTracksLate(_ late: Bool) {
        reportsTracksLate = late
    }

    private func reported(_ playlist: PublishedPlaylist) -> PublishedPlaylist {
        guard reportsTracksLate else { return playlist }
        var late = playlist
        late.tracks = []
        return late
    }

    func create(name: String, description: String?, catalogIDs: [String]) async throws -> PublishedPlaylist {
        calls.append(.create(name: name, catalogIDs: catalogIDs))
        let id = "p.\(nextID)"
        nextID += 1
        let playlist = PublishedPlaylist(
            id: id, name: name, url: URL(string: "https://music.example/\(id)"), tracks: Self.tracks(catalogIDs)
        )
        playlists[id] = playlist
        return reported(playlist)
    }

    private var isHeld = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// Fetches from now on wait for `releaseFetches()`, and then answer with
    /// the playlist as it was when they were made.
    func holdFetches() { isHeld = true }

    func releaseFetches() {
        isHeld = false
        waiting.forEach { $0.resume() }
        waiting = []
    }

    /// When on, fetches throw, as when the library can't be read.
    private var failsFetches = false

    func failFetches(_ fail: Bool) {
        failsFetches = fail
    }

    /// Playlists that are found but whose songs can't be read.
    private var unreadable: Set<String> = []

    func makeUnreadable(_ ids: Set<String>) {
        unreadable = ids
    }

    /// Playlists `findPlaylists` leaves out although they're in the library.
    private var overlooked: Set<String> = []

    func overlook(_ ids: Set<String>) {
        overlooked = ids
    }

    func findPlaylists(ids: [String]) async throws -> [String: FoundPlaylist] {
        calls.append(.find(ids: ids))
        if failsFetches { throw URLError(.notConnectedToInternet) }
        var found: [String: FoundPlaylist] = [:]
        for id in ids where playlists[id] != nil && !overlooked.contains(id) {
            found[id] = FoundPlaylist {
                guard let playlist = try await self.playlist(id: id) else {
                    throw PlaylistPublishingError.playlistNotFound(id: id)
                }
                return playlist
            }
        }
        return found
    }

    func playlist(id: String) async throws -> PublishedPlaylist? {
        calls.append(.fetch(id: id))
        if failsFetches || unreadable.contains(id) { throw URLError(.notConnectedToInternet) }
        let playlist = playlists[id]
        if isHeld { await withCheckedContinuation { waiting.append($0) } }
        return playlist
    }

    func replaceTracks(of id: String, with catalogIDs: [String]) async throws -> PublishedPlaylist {
        calls.append(.replaceTracks(id: id, catalogIDs: catalogIDs))
        guard var playlist = playlists[id] else { throw PlaylistPublishingError.playlistNotFound(id: id) }
        playlist.tracks = Self.tracks(catalogIDs)
        playlists[id] = playlist
        return reported(playlist)
    }

    func rename(_ id: String, to name: String) async throws -> PublishedPlaylist {
        calls.append(.rename(id: id, name: name))
        guard var playlist = playlists[id] else { throw PlaylistPublishingError.playlistNotFound(id: id) }
        playlist.name = name
        playlists[id] = playlist
        return playlist
    }

    func isNameTaken(_ name: String, besides id: String?) async throws -> Bool {
        playlists.values.contains { $0.id != id && EraContent.nameKey($0.name) == EraContent.nameKey(name) }
    }

    /// Adds a playlist Caffy didn't make.
    func userCreate(_ id: String, name: String) {
        playlists[id] = PublishedPlaylist(id: id, name: name, url: nil, tracks: [])
    }

    private static func tracks(_ ids: [String]) -> [PublishedTrack] {
        ids.map { PublishedTrack(id: "i.\($0)", title: "Title \($0)", artist: "Artist \($0)") }
    }
}

/// A catalog that knows a fixed set of songs. Records each lookup.
///
/// It adopts `CatalogSongLookup` in an extension: on the actor itself, Swift
/// 6.4 can wrongly mark the actor `nonisolated`, like the protocol, and refuse
/// to build. Whether it does depends on which files it compiles together.
actor FakeCatalogLookup {
    private let known: [String: CatalogSong]
    private(set) var lookups: [[String]] = []

    /// A catalog with a song for each id, titled after it.
    init(knowing ids: [String]) {
        known = Dictionary(uniqueKeysWithValues: ids.map {
            ($0, CatalogSong(id: $0, title: "Title \($0)", artist: "Artist \($0)", artworkURL: URL(string: "https://art.example/\($0).jpg")))
        })
    }
}

extension FakeCatalogLookup: CatalogSongLookup {
    func songs(catalogIDs: [String]) async throws -> [String: CatalogSong] {
        lookups.append(catalogIDs)
        return known.filter { catalogIDs.contains($0.key) }
    }
}

/// A catalog with art for every song, whose lookups a test can make fail or
/// hold up. It adopts its protocol in an extension, as `FakeCatalogLookup` does.
actor UnreliableCatalogLookup {
    private var failingIDs: Set<String>
    private var isHeld = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var lookups: [[String]] = []
    private(set) var mostAtOnce = 0
    private var underWay = 0

    /// - Parameter ids: a lookup asking for any of these fails.
    init(failingFor ids: Set<String> = []) {
        failingIDs = ids
    }

    func recover() { failingIDs = [] }

    /// Lookups from now on wait for `release()`, even if they're cancelled.
    func hold() { isHeld = true }

    func release() {
        isHeld = false
        waiting.forEach { $0.resume() }
        waiting = []
    }

    static func art(_ id: String) -> URL? { URL(string: "https://art.example/\(id).jpg") }
}

extension UnreliableCatalogLookup: CatalogSongLookup {
    func songs(catalogIDs: [String]) async throws -> [String: CatalogSong] {
        lookups.append(catalogIDs)
        underWay += 1
        mostAtOnce = max(mostAtOnce, underWay)
        defer { underWay -= 1 }
        if isHeld { await withCheckedContinuation { waiting.append($0) } } else { await Task.yield() }
        if !failingIDs.isDisjoint(with: catalogIDs) { throw URLError(.timedOut) }
        return Dictionary(uniqueKeysWithValues: catalogIDs.map {
            ($0, CatalogSong(id: $0, title: "Title \($0)", artist: "Artist \($0)", artworkURL: Self.art($0)))
        })
    }
}

/// A Photos album kept in memory. Records each photo added, or fails.
actor FakeCoverAlbum: CoverAlbum {
    /// In the order added.
    private(set) var added: [String] = []
    private let failure: CoverAlbumError?

    init(failing failure: CoverAlbumError? = nil) {
        self.failure = failure
    }

    func add(photo assetIdentifier: String) async throws {
        if let failure { throw failure }
        added.append(assetIdentifier)
    }

    func photos() async -> [String] {
        added.reversed()
    }
}

extension EraSong {
    /// A near-play era song with the given id.
    static func fixture(_ id: String, evidence: SongEvidence = .nearPlay) -> EraSong {
        EraSong(song: Song(id: id, title: "Song \(id)", artist: "Artist \(id)"), evidence: evidence, score: 1)
    }
}
