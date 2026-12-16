import Foundation
import SwiftData
import Testing
@testable import Caffy

/// Opens databases saved by past versions of Caffy with today's models.
///
/// If one of these fails after a model change, **don't ship the change**:
/// people with that version's database couldn't open it any more. Make the
/// new property optional or give it a default instead (see
/// `ListeningHistoryStore`). Never edit or replace a saved database to make
/// a test pass.
///
/// After releasing a version that changed the models, save a database from
/// it and add it to `versions`:
///
///     TEST_RUNNER_SAVE_DATABASE_TO=/tmp/caffy xcodebuild test … \
///         -only-testing:CaffyTests/SavedDatabaseTests/saveADatabase
///     sqlite3 /tmp/caffy/ListeningHistory.store 'pragma journal_mode=delete'
///     sqlite3 /tmp/caffy/default.store 'pragma journal_mode=delete'
///
/// then copy the two files to `Fixtures/Databases` as `<version>-history.store`
/// and `<version>-eras.store`.
@MainActor
struct SavedDatabaseTests {
    /// The commits the databases were saved by: the first with a listening
    /// history worth keeping, and the last before this test was added.
    nonisolated static let versions = ["2026-11-13-499326e", "2026-12-09-71f6dbf"]

    private final class BundleMarker {}

    private static func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test(arguments: versions) func stillOpensWithEverythingInIt(version: String) throws {
        let folder = try Self.makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for (saved, name) in [("history", "ListeningHistory.store"), ("eras", "default.store")] {
            let url = try #require(Bundle(for: BundleMarker.self).url(forResource: "\(version)-\(saved)", withExtension: "store"))
            try FileManager.default.copyItem(at: url, to: folder.appending(path: name))
        }

        // Not `openForApp`, which would quietly replace an era store.
        let context = ModelContext(try CaffyStore.makeContainer(folder: folder))

        let plays = try context.fetch(FetchDescriptor<RecordedPlay>(sortBy: [SortDescriptor(\.start)]))
        #expect(plays.map(\.song.title) == ["Borderline", "The Chain"])
        #expect(plays.map(\.song.genre) == ["Pop", nil])
        #expect(plays.map(\.isEstimated) == [false, true])
        #expect(try context.fetch(FetchDescriptor<LibrarySongState>()).map(\.playCount) == [5])
        #expect(try context.fetch(FetchDescriptor<ListeningCheck>()).map(\.songCount) == [50])

        let era = try #require(try context.fetch(FetchDescriptor<Era>()).first)
        #expect(era.title == "Three days in Melbourne")
        #expect(era.isFrozen)
        // Older saves keep the pre-redesign inks; they show as today's olive.
        #expect(era.palette.current == .olive)
        #expect(era.addedSongs?.map(\.song.id) == ["2"])
        #expect(era.playlist?.name == "Three days in Melbourne")
        #expect(era.moments.first?.songs?.map(\.id) == ["1"])

        // What's there can be saved again, too.
        era.title = "Changed"
        plays.first?.isMatchable = false
        try context.save()
    }

    nonisolated static let saveFolder = ProcessInfo.processInfo.environment["SAVE_DATABASE_TO"]

    /// Not a test: saves the database the one above expects. See the type.
    @Test(.enabled(if: saveFolder != nil, "Only for saving a new database"))
    func saveADatabase() throws {
        let folder = URL(filePath: try #require(Self.saveFolder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let context = ModelContext(try ModelContainer(
            for: Schema(CaffyStore.derivedModels + ListeningHistoryStore.models),
            configurations: ModelConfiguration(schema: Schema(CaffyStore.derivedModels), url: folder.appending(path: "default.store"), cloudKitDatabase: .none),
            ModelConfiguration(
                "ListeningHistory", schema: Schema(ListeningHistoryStore.models),
                url: folder.appending(path: "ListeningHistory.store"), cloudKitDatabase: .none
            )
        ))
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let first = Song(id: "1", title: "Borderline", artist: "Tame Impala", genre: "Pop")
        let second = Song(id: "2", title: "The Chain", artist: "Fleetwood Mac")

        context.insert(RecordedPlay(ListeningEvent(song: first, interval: DateInterval(start: start, duration: 0)), recordedAt: start))
        context.insert(RecordedPlay(
            ListeningEvent(song: second, interval: DateInterval(start: start + 60, duration: 600), isEstimated: true), recordedAt: start
        ))
        context.insert(LibrarySongState(key: "111", lastPlayedDate: start, playCount: 5, firstSeenAt: start))
        context.insert(ListeningCheck(at: start, songCount: 50, newExactPlays: 1, newEstimatedPlays: 1))

        let era = Era(
            title: "Three days in Melbourne", whenLabel: "2026", summary: "Mostly Tame Impala.",
            startDate: start, endDate: start + 200_000, palette: .olive
        )
        context.insert(era)
        era.eraID = "photo-1"
        era.isFrozen = true
        era.addedSongs = [EraSong(song: second, evidence: .libraryAdded, score: 2)]
        era.playlist = CaffyPlaylist(name: era.title, lastUpdated: start)
        let moment = Moment(date: start, songs: [first], photoAssetIdentifier: "photo-1")
        context.insert(moment)
        moment.momentID = "photo-1"
        moment.era = era
        try context.save()
    }
}
