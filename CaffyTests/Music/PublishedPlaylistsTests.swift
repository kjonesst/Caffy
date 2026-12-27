import Foundation
import SwiftData
import Testing
@testable import Caffy

/// Which photos the profile's playlist list looks up to stand in for covers.
@MainActor
struct PublishedPlaylistsTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        container = try CaffyStore.makeContainer(inMemory: true)
    }

    private func insertRecord(_ number: Int, coverPhotoID: String? = nil) -> PublishedPlaylistRecord {
        let record = PublishedPlaylistRecord(eraID: "e\(number)", link: PlaylistLink(
            playlistID: "p.\(number)", url: URL(string: "https://music.example/p.\(number)"), name: "Playlist \(number)",
            songIDs: [], publishedAt: Self.start
        ))
        record.coverPhotoID = coverPhotoID
        context.insert(record)
        return record
    }

    private func insertEra(_ eraID: String?, photos: [String]) {
        let era = Era(title: "Spring at home", whenLabel: "2026", summary: "", startDate: Self.start, palette: .rust)
        era.eraID = eraID
        context.insert(era)
        era.moments = photos.enumerated().map { index, photo in
            Moment(date: Self.start.addingTimeInterval(Double(index) * 60), songs: nil, photoAssetIdentifier: photo)
        }
    }

    @Test func onlyPlaylistsWithNoCoverAndNoSavedPhotoNeedTheErasPhoto() {
        let playlists = [insertRecord(1), insertRecord(2, coverPhotoID: "saved"), insertRecord(3)]

        #expect(PublishedPlaylists.erasNeedingPhoto(playlists, covered: ["p.1"]) == ["e3"])
        #expect(PublishedPlaylists.erasNeedingPhoto(playlists, covered: ["p.1", "p.3"]).isEmpty)
    }

    @Test func theErasNewestPhotoIsFoundForTheErasAskedForOnly() throws {
        insertEra("e1", photos: ["old", "new"])
        insertEra("e2", photos: ["other"])
        insertEra("e3", photos: [])
        insertEra(nil, photos: ["sample"])
        try context.save()

        #expect(PublishedPlaylists.highlightPhotos(ofEras: ["e1", "e3", "gone"], in: context) == ["e1": "new"])
        #expect(PublishedPlaylists.highlightPhotos(ofEras: [], in: context).isEmpty)
    }
}
