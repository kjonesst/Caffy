import Foundation
import SwiftData
import Testing
import UserNotifications
@testable import Caffy

/// What people really get: made-up lives (`Scenario`) lived day by day on a
/// pretend iPhone, through the real sync, planner and scheduler.
@MainActor
struct NotificationHistoryTests {
    /// Two months at home, five nights in Melbourne, two weeks at home.
    private static let beforeTrip = Scenario()
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 60)
    private static let afterTrip = beforeTrip.trip(to: .melbourne, nights: 5).live(at: .sydney, days: 14)

    private static func at(_ scenario: Scenario, day: Int, hour: Int) -> Date {
        let day = scenario.calendar.date(byAdding: .day, value: day, to: scenario.start)!
        return scenario.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
    }

    // MARK: - Trips

    @Test func aTripOpenedEveryDayIsAnnouncedOnceWithAllItsDays() async throws {
        let phone = try TestPhone(Self.afterTrip)
        try await phone.settleIn(at: Self.at(Self.afterTrip, day: 50, hour: 12))

        // Opens Caffy, and the trip's card, every evening of the trip.
        for day in 60...64 {
            try await phone.openCaffy(at: Self.at(Self.afterTrip, day: day, hour: 21))
            if let trip = try phone.trip() { phone.scheduler.noteOpened(trip, now: phone.clock.now) }
        }
        #expect(phone.center.keys.allSatisfy { !$0.hasPrefix("newTrip") })
        for day in 65...78 { try await phone.openCaffy(at: Self.at(Self.afterTrip, day: day, hour: 12)) }

        let trip = try #require(try phone.trip())
        let sent = phone.sent("newTrip")
        #expect(sent.count == 1)
        let notification = try #require(sent.first)
        #expect(notification.body == NotificationCopy.newTripBody(songs: try #require(trip.songCount), days: 6))
        let lastPhoto = try #require(trip.newestMoment?.endDate)
        #expect(notification.date >= lastPhoto.addingTimeInterval(NotificationPlanner.tripGap))
        #expect(notification.date <= lastPhoto.addingTimeInterval(NotificationPlanner.tripGap + 86_400))
    }

    @Test func aTripOpenedOnceBackHomeIsNotAnnounced() async throws {
        let phone = try TestPhone(Self.afterTrip)
        try await phone.settleIn(at: Self.at(Self.afterTrip, day: 50, hour: 12))
        try await phone.openCaffy(at: Self.at(Self.afterTrip, day: 67, hour: 12))
        phone.scheduler.noteOpened(try #require(try phone.trip()), now: phone.clock.now)
        for day in 68...78 { try await phone.openCaffy(at: Self.at(Self.afterTrip, day: day, hour: 12)) }

        #expect(phone.sent("newTrip").isEmpty)
    }

    /// Three nights without a photo, in the middle: one trip, counted whole.
    @Test func aQuietStretchDoesNotEndATrip() async throws {
        let life = Self.beforeTrip.trip(to: .melbourne, nights: 2).gap(days: 2).trip(to: .melbourne, nights: 2)
            .live(at: .sydney, days: 14)
        let phone = try TestPhone(life)
        try await phone.settleIn(at: Self.at(life, day: 50, hour: 12))
        for day in 60...81 { try await phone.openCaffy(at: Self.at(life, day: day, hour: 12)) }

        #expect(try phone.eras().filter { $0.kind == .trip }.count == 1)
        #expect(phone.sent("newTrip").count == 1)
        #expect(phone.sent("newTrip").first?.body.contains("those 8 days") == true)
    }

    /// Opening Caffy once, with a photo taken back home, is enough: iOS
    /// delivers it later.
    @Test func aTripIsAnnouncedWithoutOpeningCaffyAgain() async throws {
        let phone = try TestPhone(Self.afterTrip)
        try await phone.settleIn(at: Self.at(Self.afterTrip, day: 50, hour: 12))
        try await phone.openCaffy(at: Self.at(Self.afterTrip, day: 68, hour: 23))
        let lastPhoto = try #require(try phone.trip()?.newestMoment?.endDate)
        try #require(phone.clock.now.timeIntervalSince(lastPhoto) < NotificationPlanner.tripGap)
        try #require(phone.sent("newTrip").isEmpty)
        phone.pass(to: Self.at(Self.afterTrip, day: 78, hour: 12))

        #expect(phone.sent("newTrip").count == 1)
    }

    /// A trip taken with Caffy closed, seen first by a background run. The
    /// user is still away, so the last photo is the only sign.
    @Test func aTripTakenWithCaffyClosedIsAnnouncedByABackgroundRun() async throws {
        let life = Self.beforeTrip.trip(to: .melbourne, nights: 5).gap(days: 14)
        let phone = try TestPhone(life)
        try await phone.settleIn(at: Self.at(life, day: 59, hour: 12))
        // Runs during the trip, soon after it, and once it has surely ended.
        for day in [62, 67, 70] { try await phone.openCaffy(at: Self.at(life, day: day, hour: 3)) }
        phone.pass(to: Self.at(life, day: 78, hour: 12))

        #expect(phone.sent("newTrip").count == 1)
        #expect(phone.sent("newTrip").first?.body.contains("those 6 days") == true)
    }

    // MARK: - Closed eras

    /// How long after its last photo the first home era was seen to close,
    /// in days, having opened Caffy every other day.
    private func closeLag(_ life: Scenario, from day: Int, on phone: TestPhone) async throws -> Double {
        let id = try #require(try phone.eras().first).eraID
        var days = day
        while Self.at(life, day: days, hour: 12) <= life.now {
            try await phone.openCaffy(at: Self.at(life, day: days, hour: 12))
            days += 2
        }
        let era = try #require(try phone.eras().first { $0.eraID == id })
        let closed = try #require(phone.scheduler.loadLedger(now: phone.clock.now).closed[id ?? ""])
        return closed.timeIntervalSince(try #require(era.endDate)) / 86_400
    }

    /// No photos for five weeks: it closes after three.
    @Test func anEraClosedByAGapIsAnnounced() async throws {
        let life = Self.beforeTrip.gap(days: 35)
        let phone = try TestPhone(life)
        // Settling in opens the era while it's still going, and the user looks
        // again in its last quiet weeks. Neither is seeing it closed.
        try await phone.settleIn(at: Self.at(life, day: 40, hour: 12))
        try await phone.openCaffy(at: Self.at(life, day: 68, hour: 12))
        phone.scheduler.noteOpened(try #require(try phone.eras().first), now: phone.clock.now)

        let lag = try await closeLag(life, from: 69, on: phone)
        #expect((21...45).contains(lag))
        #expect(phone.sent("eraClosed").count == 1)
    }

    /// New music, and a new era a month later.
    @Test func anEraClosedByAChangeInMusicIsAnnounced() async throws {
        let life = Self.beforeTrip.listen(to: "Bonobo", genre: "Electronic").live(at: .sydney, days: 50)
        let phone = try TestPhone(life)
        try await phone.settleIn(at: Self.at(life, day: 59, hour: 12))

        let lag = try await closeLag(life, from: 60, on: phone)
        #expect((21...45).contains(lag))
        #expect(phone.sent("eraClosed").count == 1)
    }

    /// Steady music: cut once it's too long.
    @Test func anEraClosedForBeingTooLongIsAnnounced() async throws {
        let life = Self.beforeTrip.live(at: .sydney, days: 80)
        let phone = try TestPhone(life)
        try await phone.settleIn(at: Self.at(life, day: 100, hour: 12))

        let lag = try await closeLag(life, from: 101, on: phone)
        #expect(lag > 21)
        #expect(phone.sent("eraClosed").count == 1)
    }

    @Test func aClosedEraOpenedOnceClosedIsNotAnnounced() async throws {
        let life = Self.beforeTrip.gap(days: 35)
        let phone = try TestPhone(life)
        try await phone.settleIn(at: Self.at(life, day: 40, hour: 12))
        try await phone.openCaffy(at: Self.at(life, day: 84, hour: 12))
        let era = try #require(try phone.eras().first)
        try #require(era.endDate != nil)
        phone.scheduler.noteOpened(era, now: phone.clock.now)
        phone.pass(to: life.now)

        #expect(phone.sent("eraClosed").isEmpty)
    }

    /// Someone new, with years of photos: none of their past is news.
    @Test func erasFromBeforeCaffyAreNotAnnounced() async throws {
        let life = Self.afterTrip.gap(days: 30).live(at: .sydney, days: 150).gap(days: 25).live(at: .sydney, days: 40)
        let phone = try TestPhone(life)
        let last = life.calendar.dateComponents([.day], from: life.start, to: life.now).day!
        for day in (last - 20)..<last { try await phone.openCaffy(at: Self.at(life, day: day, hour: 12)) }

        #expect(try phone.eras().filter { $0.endDate != nil }.count >= 3)
        #expect(phone.sent("eraClosed").isEmpty)
        #expect(phone.sent("newTrip").isEmpty)
    }

    // MARK: - The rules, over a whole year

    @Test func ayearKeepsEveryRule() async throws {
        let life = Self.afterTrip
            .live(at: .sydney, days: 60).listen(to: "Bonobo", genre: "Electronic").live(at: .sydney, days: 60)
            .trip(to: .hobart, nights: 3).live(at: .sydney, days: 40).gap(days: 30)
            .listen(to: "Tame Impala", genre: "Psychedelic").live(at: .sydney, days: 60)
            .trip(to: .wollongong, nights: 2).live(at: .sydney, days: 50)
        let phone = try TestPhone(life)
        let last = life.calendar.dateComponents([.day], from: life.start, to: life.now).day!
        for day in stride(from: 40, to: last, by: 3) { try await phone.openCaffy(at: Self.at(life, day: day, hour: 12)) }

        let sent = phone.center.delivered
        #expect(phone.sent("firstPlaylist").count == 1)
        #expect(phone.sent("newTrip").count == 3)
        #expect(phone.sent("eraClosed").count >= 2)
        #expect(Set(sent.map(\.key)).count == sent.count)
        #expect(Set(sent.map { life.day(of: $0.date) }).count == sent.count)
        #expect(sent.allSatisfy { !$0.body.contains("0 songs") || $0.body.contains("10 songs") })
    }

    @Test func erasWithNoSongsAreNeverAnnounced() async throws {
        let life = Scenario().live(at: .sydney, days: 60).trip(to: .melbourne, nights: 5).live(at: .sydney, days: 14).gap(days: 35)
        let phone = try TestPhone(life)
        for day in stride(from: 40, to: 114, by: 2) { try await phone.openCaffy(at: Self.at(life, day: day, hour: 12)) }

        #expect(try phone.eras().contains { $0.kind == .trip })
        #expect(phone.center.delivered.isEmpty)
    }
}

/// How `NotificationScheduler` talks to iOS, and what can happen meanwhile.
@MainActor
struct NotificationSchedulerTests {
    /// Just back from Melbourne, with the trip's notification to come.
    private static let life = Scenario()
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 60)
        .trip(to: .melbourne, nights: 3)
        .live(at: .sydney, days: 5)

    private func phone() async throws -> TestPhone {
        let phone = try TestPhone(Self.life)
        try await phone.settleIn(at: Self.life.now)
        return phone
    }

    @Test func anEraOpenedWhilePlanningIsNotAnnounced() async throws {
        let phone = try await phone()
        try #require(phone.center.keys.contains { $0.hasPrefix("newTrip") })
        let trip = try #require(try phone.trip())

        // While Caffy waits to hear whether it may send any.
        phone.center.onIsAllowed = { phone.scheduler.noteOpened(trip, now: Self.life.now) }
        await phone.replan()
        #expect(phone.center.onIsAllowed == nil)
        #expect(!phone.center.keys.contains { $0.hasPrefix("newTrip") })
        #expect(phone.scheduler.loadLedger(now: Self.life.now).opened[try #require(trip.eraID)] != nil)
        await phone.replan()
        #expect(!phone.center.keys.contains { $0.hasPrefix("newTrip") })
    }

    @Test func anEraOpenedWhileIOSAddsItsNotificationIsNotAnnounced() async throws {
        let phone = try await phone()
        let trip = try #require(try phone.trip())

        phone.center.onAdd = { phone.scheduler.noteOpened(trip, now: Self.life.now) }
        await phone.replan()
        #expect(phone.center.onAdd == nil)
        #expect(!phone.center.keys.contains { $0.hasPrefix("newTrip") })
        #expect(phone.scheduler.loadLedger(now: Self.life.now).opened[try #require(trip.eraID)] != nil)
    }

    /// It could otherwise arrive with the era's card still open.
    @Test func openingAnEraCancelsItsNotificationStraightAway() async throws {
        let phone = try await phone()
        phone.scheduler.noteOpened(try #require(try phone.trip()), now: Self.life.now)

        #expect(!phone.center.keys.contains { $0.hasPrefix("newTrip") })
    }

    @Test func withoutAppleMusicNothingIsScheduled() async throws {
        let phone = try await phone()
        try #require(!phone.center.keys.isEmpty)

        await phone.replan(library: .needsSubscription(canSubscribe: true))
        #expect(phone.center.keys.isEmpty)
        // Offline now: the last answer stands.
        await phone.replan(library: .unknown)
        #expect(phone.center.keys.isEmpty)
        await phone.replan(library: .canAddToLibrary)
        #expect(!phone.center.keys.isEmpty)
        await phone.replan(library: .unknown)
        #expect(!phone.center.keys.isEmpty)
        await phone.replan(music: .denied, library: .unknown)
        #expect(phone.center.keys.isEmpty)
    }

    /// Launching, leaving and coming back each ask for a plan.
    @Test func aPlanIsOnlyMadeAgainOnceSomethingChanges() async throws {
        let phone = try await phone()
        let now = Self.life.now
        let eras = UUID()
        await phone.replan(erasVersion: eras)
        let planned = phone.center.keys.sorted()
        let added = phone.center.added
        try #require(planned.contains { $0.hasPrefix("newTrip") })
        await phone.replan(erasVersion: eras)
        #expect(phone.center.added == added)

        // Each of these could change the plan.
        await phone.replan(erasVersion: UUID())
        #expect(phone.center.added == added + planned.count)
        await phone.replan(library: .needsSubscription(canSubscribe: true), erasVersion: eras)
        #expect(phone.center.keys.isEmpty)
        await phone.replan(erasVersion: eras)
        #expect(phone.center.keys.sorted() == planned)
        let before = phone.center.added
        phone.clock.now = now.addingTimeInterval(59 * 60)
        await phone.replan(erasVersion: eras)
        #expect(phone.center.added == before)
        phone.clock.now = now.addingTimeInterval(61 * 60)
        await phone.replan(erasVersion: eras)
        #expect(phone.center.added > before)
        phone.scheduler.noteOpened(try #require(try phone.trip()), now: phone.clock.now)
        await phone.replan(erasVersion: eras)
        #expect(!phone.center.keys.contains { $0.hasPrefix("newTrip") })
    }

    @Test func aNotificationIOSRefusedIsTriedAgain() async throws {
        let phone = try await phone()
        let eras = UUID()
        phone.center.refuses = true
        await phone.replan(erasVersion: eras)
        #expect(phone.center.keys.isEmpty)
        phone.center.refuses = false
        await phone.replan(erasVersion: eras)
        #expect(!phone.center.keys.isEmpty)
    }

    /// The eras are read off the main actor, so a sync can delete some
    /// halfway. Moments not read by then would crash SwiftData.
    @Test func erasDeletedWhileTheyAreReadDoNotCrash() async throws {
        let phone = try await phone()
        let background = ModelContext(phone.container)
        let saved = try Era.fetchWhole(in: background)
        for era in try phone.eras() { phone.container.mainContext.delete(era) }
        try phone.container.mainContext.save()

        // A year on, so the first weeks' photos are "on this day" memories.
        let later = try #require(Self.life.calendar.date(byAdding: .year, value: 1, to: Self.life.start))
        let inputs = NotificationInputs(
            eras: saved, planner: NotificationPlanner(calendar: Self.life.calendar, now: later),
            places: .empty, openCounts: [:]
        )
        #expect(inputs.eras.count == saved.count)
        #expect(!inputs.memories.isEmpty)
    }

    @Test func aNotificationIOSRefusedDoesNotCountAsSent() async throws {
        let phone = try await phone()
        phone.center.refuses = true
        await phone.replan()

        #expect(phone.scheduler.loadLedger(now: Self.life.now).scheduled.isEmpty)
    }

    @Test func notificationsShowWhileCaffyIsOpen() {
        #expect(NotificationRouter.presentation == [.banner, .list])
    }

    /// iOS cancels a background run whose time is up; it must end then.
    @Test func aBackgroundRunEndsWhenItsTimeIsUp() async {
        let (never, continuation) = AsyncStream.makeStream(of: Void.self)
        let work = Task { for await _ in never {} }
        let run = Task { await BackgroundRecording.finish(work) }
        run.cancel()
        await run.value
        #expect(!work.isCancelled)
        continuation.finish()
        await BackgroundRecording.finish(work)
    }
}

// MARK: - A pretend iPhone

/// Read from background tasks too, but only set between syncs.
private nonisolated final class PhoneClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

/// Holds a scenario's photos and plays up to its clock's time, and Caffy.
@MainActor
private final class TestPhone {
    let clock: PhoneClock
    let center: FakeNotificationCenter
    let scheduler: NotificationScheduler
    let container: ModelContainer
    private let sync: LibrarySync

    private struct Library: PhotoLibraryReader {
        let items: [PhotoItem]
        let clock: PhoneClock
        func photos() async -> [PhotoItem]? {
            let now = clock.now
            return items.filter { $0.creationDate <= now }
        }
    }

    private struct Listening: ListeningSource {
        let events: [ListeningEvent]
        let clock: PhoneClock
        func plays(in interval: DateInterval) async throws -> [ListeningEvent] {
            let now = clock.now
            return try await MockListeningSource(events: events.filter { $0.interval.end <= now }).plays(in: interval)
        }
    }

    init(_ life: Scenario) throws {
        let clock = PhoneClock(life.start)
        self.clock = clock
        center = FakeNotificationCenter(calendar: life.calendar)
        container = try ModelContainer(
            for: Era.self, Moment.self, Place.self, CaffyPlaylist.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        scheduler = NotificationScheduler(center: center, defaults: defaults, calendar: life.calendar) { .empty }
        let photos = life.moments.flatMap { moment in
            moment.photoIDs.enumerated().map { index, id in
                PhotoItem(
                    id: id, creationDate: moment.start.addingTimeInterval(Double(index) * 5 * 60),
                    coordinate: moment.coordinate, aspectRatio: moment.coverAspectRatio
                )
            }
        }
        sync = LibrarySync(
            context: container.mainContext,
            reader: Library(items: photos, clock: clock),
            listening: Listening(events: life.plays, clock: clock),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: life.calendar,
            now: { clock.now },
            defaults: defaults
        )
    }

    /// Syncs and plans, as opening Caffy or a background run does.
    func openCaffy(at date: Date) async throws {
        pass(to: date)
        let outcome = await sync.sync()
        try #require(outcome.isSynced)
        await replan()
    }

    /// Someone who has used Caffy for a while, and seen their first playlist.
    func settleIn(at date: Date) async throws {
        try await openCaffy(at: date.addingTimeInterval(-3 * 86_400))
        scheduler.noteOpened(try #require(try eras().first), now: clock.now)
        try await openCaffy(at: date)
    }

    func replan(
        music: MusicAccess = .authorized, library: MusicLibraryAccess = .canAddToLibrary, erasVersion: UUID? = nil
    ) async {
        await scheduler.replan(
            context: container.mainContext, photosReadAt: sync.lastPhotoRead, music: music, library: library,
            erasVersion: erasVersion, now: clock.now
        )
    }

    /// Time goes by with Caffy closed.
    func pass(to date: Date) {
        clock.now = date
        center.deliver(until: date)
    }

    func eras() throws -> [Era] {
        try container.mainContext.fetch(FetchDescriptor<Era>(sortBy: [SortDescriptor(\.startDate)]))
    }

    func trip() throws -> Era? { try eras().last { $0.kind == .trip } }

    func sent(_ kind: String) -> [FakeNotificationCenter.Delivered] {
        center.delivered.filter { $0.key.hasPrefix(kind) }
    }
}

/// Delivers what's scheduled as its time comes, like iOS.
@MainActor
private final class FakeNotificationCenter: NotificationCenterClient {
    struct Delivered {
        let key: String
        let date: Date
        let body: String
    }

    private let calendar: Calendar
    private var pending: [String: Delivered] = [:]
    private(set) var delivered: [Delivered] = []
    var refuses = false
    /// How many notifications have been added in all.
    private(set) var added = 0
    /// Run once, the next time each is called.
    var onIsAllowed: (() -> Void)?
    var onAdd: (() -> Void)?

    init(calendar: Calendar) { self.calendar = calendar }

    /// What's scheduled, without Caffy's prefix.
    var keys: [String] { pending.values.map(\.key) }

    func isAllowed() async -> Bool {
        onIsAllowed?()
        onIsAllowed = nil
        return true
    }

    func pendingIDs() async -> [String] { Array(pending.keys) }

    func add(_ request: UNNotificationRequest) async throws {
        if refuses { throw CancellationError() }
        added += 1
        onAdd?()
        onAdd = nil
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        pending[request.identifier] = Delivered(
            key: String(request.identifier.dropFirst(NotificationScheduler.idPrefix.count)),
            date: try #require(calendar.date(from: trigger.dateComponents)),
            body: request.content.body
        )
    }

    func removePending(_ ids: [String]) { ids.forEach { pending[$0] = nil } }

    func deliver(until now: Date) {
        delivered += pending.values.filter { $0.date <= now }.sorted { $0.date < $1.date }
        pending = pending.filter { $0.value.date > now }
    }
}
