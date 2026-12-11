import Foundation
import SwiftData
import Testing
@testable import Caffy

/// Tests for `EraChanges`: comparing off the main actor and then changing the
/// app's context must end exactly where `EraStore.save` does, and objects
/// already on screen must see it.
@MainActor
struct EraChangesTests {
    private static let day: TimeInterval = 24 * 60 * 60

    private nonisolated static let start = Scenario()
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 63)
        .listen(to: "Fred again..", genre: "Electronic")
        .trip(to: .melbourne, nights: 3)
        .live(at: .sydney, days: 40)

    /// A container on disk, as in the app: in-memory stores merge differently.
    @MainActor private final class Database {
        nonisolated let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let container: ModelContainer
        var context: ModelContext { container.mainContext }

        init() throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            container = try CaffyStore.makeContainer(folder: folder)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        /// Everything saved, as text, read by a context that has seen nothing.
        func contents() throws -> [String] {
            try Self.contents(ModelContext(container))
        }

        static func contents(_ context: ModelContext) throws -> [String] {
            func describe(_ values: Any) -> String {
                Mirror(reflecting: values).children.map { "\($0.label ?? "")=\($0.value)" }.joined(separator: " ")
            }
            let eras = try context.fetch(FetchDescriptor<Era>()).map { era in
                "\(describe(Era.Values(era))) | \(era.playlist?.name ?? "none") \(era.playlist?.lastUpdated.description ?? "")"
                    + " | \(era.moments.compactMap(\.momentID).sorted())"
            }
            let moments = try context.fetch(FetchDescriptor<Moment>()).map { moment in
                "\(describe(Moment.Values(moment))) | \(moment.era?.eraID ?? "none")"
            }
            return eras.sorted() + moments.sorted()
        }
    }

    /// Runs the pipeline with what `database` has frozen.
    private func result(_ scenario: Scenario, moments: [PhotoMoment]? = nil, in database: Database) async throws -> EraPipelineResult {
        let frozen = try EraStore(context: ModelContext(database.container)).frozenEras()
        return await PipelineHarness.run(scenario, moments: moments, frozen: frozen)
    }

    // MARK: - Same result as saving directly

    /// One change to the library after another, each made both ways.
    @Test func endsWhereSavingDirectlyDoes() async throws {
        let direct = try Database()
        let compared = try Database()
        for database in [direct, compared] {
            try await SampleData.insert(into: database.context, now: Self.start.now, calendar: Self.start.calendar)
        }

        let grown = Self.start.live(at: .sydney, days: 30)
        let first = try #require(grown.moments.first)
        let early = PhotoMoment(
            id: "early", start: first.start.addingTimeInterval(-Self.day), end: first.start.addingTimeInterval(-Self.day),
            photoIDs: ["early"], coverID: "early", coverAspectRatio: 1, coordinate: SamplePlace.sydney.coordinate
        )
        let silent = Scenario().live(at: .sydney, days: 63).trip(to: .melbourne, nights: 3).live(at: .sydney, days: 40)
        let steps: [(Scenario, [PhotoMoment])] = [
            (silent, silent.moments),
            (Self.start, Self.start.moments),
            (grown, grown.moments),
            (grown, [early] + grown.moments),
            // Photos deleted: some, then a whole trip.
            (grown, grown.moments.enumerated().filter { $0.offset % 3 != 0 }.map(\.element)),
            (grown, Array(grown.moments.suffix(10))),
            (grown, [])
        ]
        for (index, (scenario, moments)) in steps.enumerated() {
            let a = try await result(scenario, moments: moments, in: direct)
            try EraStore(context: direct.context).save(a, moments: moments, now: scenario.now)

            let b = try await result(scenario, moments: moments, in: compared)
            let changes = try await EraChanges.prepare(b, moments: moments, now: scenario.now, container: compared.container)
            try changes.apply(to: compared.context)

            let expected = try direct.contents()
            #expect(try compared.contents() == expected, "step \(index)")
            // The app's own context agrees with what's saved.
            #expect(try Database.contents(compared.context) == expected, "step \(index), app's context")
        }
    }

    @Test func savingTheSameAgainChangesNothing() async throws {
        let database = try Database()
        for _ in 0..<2 {
            let result = try await result(Self.start, in: database)
            try await EraChanges.prepare(result, moments: Self.start.moments, now: Self.start.now, container: database.container)
                .apply(to: database.context)
        }
        let result = try await result(Self.start, in: database)
        let changes = try await EraChanges.prepare(result, moments: Self.start.moments, now: Self.start.now, container: database.container)
        #expect(changes.isEmpty)
    }

    /// A first sync is saved in the background; the app has to see all of it.
    @Test func aFirstSyncReachesTheAppsContext() async throws {
        let database = try Database()
        #expect(try database.context.fetch(FetchDescriptor<Era>()).isEmpty)
        let result = try await result(Self.start, in: database)
        let changes = try await EraChanges.prepare(result, moments: Self.start.moments, now: Self.start.now, container: database.container)
        #expect(changes.isEmpty)

        let eras = try database.context.fetch(FetchDescriptor<Era>())
        #expect(eras.count == result.eras.count)
        #expect(eras.allSatisfy { !$0.moments.isEmpty && $0.playlist != nil })
        #expect(try Database.contents(database.context) == database.contents())
    }

    // MARK: - What's on screen

    @Test func objectsTheAppHoldsSeeTheChanges() async throws {
        let database = try Database()
        let context = database.context
        let silent = Scenario().live(at: .sydney, days: 63).trip(to: .melbourne, nights: 3).live(at: .sydney, days: 40)
        try EraStore(context: context).save(try await result(silent, in: database), moments: silent.moments, now: silent.now)
        let moments = try context.fetch(FetchDescriptor<Moment>())
        let trip = try #require(try context.fetch(FetchDescriptor<Era>()).first { $0.kind == .trip })
        #expect(moments.allSatisfy { ($0.songs ?? []).isEmpty })

        // Songs arrive, and the trip's photos are deleted.
        let tripIDs = Set(trip.moments.compactMap(\.momentID))
        let kept = Self.start.moments.filter { !tripIDs.contains($0.id) }
        let changes = try await EraChanges.prepare(
            try await result(Self.start, moments: kept, in: database), moments: kept, now: Self.start.now, container: database.container
        )
        try changes.apply(to: context)

        #expect(!trip.isLive)
        #expect(moments.contains { $0.isLive && !($0.songs ?? []).isEmpty })
        #expect(moments.filter(\.isLive).count == kept.count)
    }

    /// Publishing can link a playlist while a sync is comparing.
    @Test func aPlaylistLinkedMeanwhileKeepsItsLink() async throws {
        let database = try Database()
        let context = database.context
        try EraStore(context: context).save(try await result(Self.start, in: database), moments: Self.start.moments, now: Self.start.now)

        let grown = Self.start.listen(to: "Khruangbin", genre: "Funk").live(at: .sydney, days: 5)
        let changes = try await EraChanges.prepare(
            try await result(grown, in: database), moments: grown.moments, now: grown.now, container: database.container
        )
        let era = try #require(try context.fetch(FetchDescriptor<Era>()).first(where: \.isCurrent))
        era.playlist?.appleMusicID = "p.1"
        try context.save()
        try changes.apply(to: context)

        #expect(era.playlist?.appleMusicID == "p.1")
        #expect(era.playlist?.lastUpdated == grown.now)
    }

    // MARK: - Nothing left out

    /// A new attribute that isn't copied would silently never be saved.
    @Test func everyAttributeIsCopied() throws {
        func saved(_ name: String) throws -> Set<String> {
            let entity = try #require(Schema([Era.self, Moment.self, Place.self, CaffyPlaylist.self]).entitiesByName[name])
            return Set(entity.attributes.map(\.name))
        }
        func copied(_ values: Any) -> Set<String> {
            Set(Mirror(reflecting: values).children.compactMap(\.label))
        }
        let era = Era(title: "", whenLabel: "", summary: "", startDate: .now, palette: .rust)
        #expect(try copied(Era.Values(era)) == saved("Era"))
        #expect(try copied(Moment.Values(Moment(date: .now, songs: nil))) == saved("Moment"))
    }
}
