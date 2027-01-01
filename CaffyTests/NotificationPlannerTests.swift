import Foundation
import Testing
@testable import Caffy

/// `NotificationPlanner` decides what Caffy notifies about, and when.
struct NotificationPlannerTests {
    // MARK: - Fixtures

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT")!
        return calendar
    }()

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// 9 am on 10 June 2027.
    private static let now = date(2027, 6, 10, 9)
    private static let planner = NotificationPlanner(calendar: calendar, now: now)
    /// Caffy has been in use for a long time.
    private static let ledger = NotificationLedger(firstUsed: date(2027, 1, 1))

    private static func trip(
        _ id: String = "trip",
        from start: Date = date(2027, 6, 2),
        lastPhoto: Date = date(2027, 6, 5, 18),
        songs: Int = 23,
        place: String? = "Lisbon",
        isBackHome: Bool = false
    ) -> NotificationPlanner.EraSummary {
        .init(id: id, kind: .trip, title: "Four days in Lisbon", placeName: place,
              start: start, end: lastPhoto, lastPhoto: lastPhoto, songCount: songs, isBackHome: isBackHome)
    }

    private static func closedHome(
        _ id: String = "home",
        end: Date = date(2027, 5, 10),
        closedAt: Date? = date(2027, 6, 9),
        songs: Int = 40
    ) -> NotificationPlanner.EraSummary {
        .init(id: id, kind: .home, title: "Autumn in Hobart", placeName: "Hobart",
              start: date(2027, 3, 1), end: end, lastPhoto: end, songCount: songs, closedAt: closedAt)
    }

    private static func memory(_ date: Date, era: String = "old", place: String? = "Porto") -> NotificationPlanner.Memory {
        .init(eraID: era, date: date, placeName: place, songTitle: "Song", artist: "Artist")
    }

    private func plan(
        eras: [NotificationPlanner.EraSummary] = [],
        memories: [NotificationPlanner.Memory] = [],
        usualHour: Int = 18,
        ledger: NotificationLedger = Self.ledger,
        planner: NotificationPlanner = Self.planner
    ) -> [NotificationPlanner.Planned] {
        planner.plan(eras: eras, memories: memories, usualHour: usualHour, ledger: ledger)
    }

    // MARK: - Trips

    @Test func aTripIsAnnouncedOnceItHasEnded() throws {
        let planned = try #require(plan(eras: [Self.trip()]).first)

        #expect(planned.date == Self.date(2027, 6, 10, 19, 30))
        #expect(planned.key == "newTrip:trip")
        #expect(planned.eraID == "trip")
        #expect(planned.title == "Your Lisbon trip has a soundtrack")
        #expect(planned.body == "23 songs from those 4 days, with your photos.")
    }

    /// There can be several a month.
    @Test func anOutingIsNotAnnounced() {
        let day = Self.date(2027, 6, 5, 18)
        let outing = NotificationPlanner.EraSummary(
            id: "outing", kind: .outing, title: "A Saturday in Sintra", placeName: "Sintra",
            start: day, end: day, lastPhoto: day, songCount: 9, isBackHome: true
        )
        #expect(plan(eras: [outing]).isEmpty)
    }

    @Test func aTripThatMayStillBeGoingIsNotAnnounced() {
        #expect(plan(eras: [Self.trip(lastPhoto: Self.date(2027, 6, 6, 9, 1))]).isEmpty)
        #expect(plan(eras: [Self.trip(lastPhoto: Self.date(2027, 6, 6, 9))]).count == 1)
    }

    /// Four days without photos say nothing when Caffy hasn't looked since.
    @Test func aTripHasOnlyEndedIfThePhotosWereReadSince() {
        let stale = NotificationPlanner(calendar: Self.calendar, now: Self.now, photosReadAt: Self.date(2027, 6, 7))

        #expect(plan(eras: [Self.trip()], planner: stale).isEmpty)
    }

    @Test func backHomeATripIsScheduledForWhenTheGapIsOver() throws {
        let trip = Self.trip(lastPhoto: Self.date(2027, 6, 9, 18), isBackHome: true)
        let planned = try #require(plan(eras: [trip]).first)

        #expect(planned.date == Self.date(2027, 6, 13, 19, 30))
    }

    @Test func aTripWithoutAPlaceUsesItsTitle() throws {
        let planned = try #require(plan(eras: [Self.trip(place: nil)]).first)

        #expect(planned.title == "Four days in Lisbon has a soundtrack")
    }

    @Test func tripsTheUserOpenedAreNotAnnounced() {
        var ledger = Self.ledger
        ledger.opened["trip"] = Self.date(2027, 6, 5, 20)

        #expect(plan(eras: [Self.trip()], ledger: ledger).isEmpty)
    }

    @Test func tripsOpenedBeforeTheyEndedAreStillAnnounced() {
        var ledger = Self.ledger
        ledger.opened["trip"] = Self.date(2027, 6, 4, 20)

        #expect(plan(eras: [Self.trip()], ledger: ledger).count == 1)
    }

    @Test func tripsWithNoSongsAreNotAnnounced() {
        #expect(plan(eras: [Self.trip(songs: 0)]).isEmpty)
    }

    @Test func oldTripsAreNotAnnounced() {
        let old = Self.trip(from: Self.date(2027, 5, 20), lastPhoto: Self.date(2027, 5, 25))

        #expect(plan(eras: [old]).isEmpty)
    }

    @Test func nothingIsSentTwice() {
        var ledger = Self.ledger
        ledger.delivered = [.init(key: "newTrip:trip", date: Self.date(2027, 6, 9, 19, 30))]

        #expect(plan(eras: [Self.trip()], ledger: ledger).isEmpty)
    }

    // MARK: - Closed eras

    @Test func aClosedHomeEraIsAnnounced() throws {
        let planned = try #require(plan(eras: [Self.closedHome()]).first)

        #expect(planned.key == "eraClosed:home")
        #expect(planned.title == "Autumn in Hobart")
        #expect(planned.body == "That chapter's closed. Here's what it sounded like: 40 songs.")
        #expect(planned.date == Self.date(2027, 6, 10, 19, 30))
    }

    @Test func aClosedEraOpenedSinceItEndedIsNotAnnounced() {
        var ledger = Self.ledger
        ledger.opened["home"] = Self.date(2027, 6, 9, 20)

        #expect(plan(eras: [Self.closedHome()], ledger: ledger).isEmpty)
    }

    /// Nobody knew it had closed yet, a week after its last photo.
    @Test func aClosedEraOpenedBeforeCaffyNoticedIsStillAnnounced() {
        var ledger = Self.ledger
        ledger.opened["home"] = Self.date(2027, 5, 17)

        #expect(plan(eras: [Self.closedHome()], ledger: ledger).count == 1)
    }

    @Test func theCurrentEraAndLongClosedErasAreNotAnnounced() {
        let current = NotificationPlanner.EraSummary(
            id: "now", kind: .home, title: "Winter at home", placeName: nil,
            start: Self.date(2027, 6, 1), end: nil, lastPhoto: Self.date(2027, 6, 9), songCount: 10
        )

        #expect(plan(eras: [current, Self.closedHome(closedAt: Self.date(2027, 5, 26))]).isEmpty)
        // Already closed when Caffy first saw it.
        #expect(plan(eras: [Self.closedHome(closedAt: nil)]).isEmpty)
    }

    // MARK: - Rules

    @Test func atMostOneADayWithTripsFirst() {
        let planned = plan(eras: [Self.closedHome(), Self.trip()])

        #expect(planned.map(\.key) == ["newTrip:trip", "eraClosed:home"])
        #expect(planned.map(\.date) == [Self.date(2027, 6, 10, 19, 30), Self.date(2027, 6, 11, 19, 30)])
    }

    @Test func aDayWithASentNotificationIsSkipped() throws {
        var ledger = Self.ledger
        ledger.delivered = [.init(key: "onThisDay:2027-06-10", date: Self.date(2027, 6, 10, 8))]

        let planned = try #require(plan(eras: [Self.trip()], ledger: ledger).first)

        #expect(planned.date == Self.date(2027, 6, 11, 19, 30))
    }

    @Test func nothingArrivesInTheFirstTwoDays() {
        let ledger = NotificationLedger(firstUsed: Self.now)

        let planned = plan(eras: [Self.trip(), Self.closedHome()], memories: [Self.memory(Self.date(2026, 6, 10, 15))], ledger: ledger)

        #expect(!planned.isEmpty)
        #expect(planned.allSatisfy { $0.date >= Self.now.addingTimeInterval(48 * 3_600) })
    }

    @Test func onThisDayIsScheduledAMonthAhead() throws {
        let planned = plan(memories: (1...60).map { Self.memory(Self.date(2026, 6, 10).addingTimeInterval(Double($0) * 86_400)) })

        #expect(planned.count == 10)
        #expect(try #require(planned.last).date > Self.now.addingTimeInterval(26 * 86_400))
        #expect(planned.allSatisfy { $0.date <= Self.now.addingTimeInterval(30 * 86_400) })
        #expect(Self.planner.memoryDays.contains(MonthDay(Self.date(2027, 7, 10), calendar: Self.calendar)))
    }

    @Test func erasAreScheduledAtMostAWeekAhead() {
        let eras = (1...10).map { Self.trip("trip\($0)") }

        #expect(plan(eras: eras).count == 7)
    }

    // MARK: - The first playlist

    private static let current = NotificationPlanner.EraSummary(
        id: "now", kind: .home, title: "Winter in Hobart", placeName: "Hobart",
        start: date(2027, 5, 20), end: nil, lastPhoto: date(2027, 6, 9), songCount: 12
    )

    @Test func theFirstPlaylistSkipsTheQuietDays() throws {
        let planned = plan(eras: [Self.closedHome(), Self.current], ledger: .new(now: Self.now))

        let first = try #require(planned.first)
        #expect(first.key == "firstPlaylist:now")
        // Not before ten in the morning.
        #expect(first.date == Self.date(2027, 6, 10, 10))
        #expect(first.title == "Your first playlist is ready")
        #expect(first.body == "Winter in Hobart: 12 songs, with your photos.")
        // Nothing else does.
        #expect(planned.dropFirst().allSatisfy { $0.date >= Self.now.addingTimeInterval(48 * 3_600) })
    }

    @Test func inTheDaytimeTheFirstPlaylistIsAnnouncedRightAway() throws {
        let afternoon = NotificationPlanner(calendar: Self.calendar, now: Self.date(2027, 6, 10, 15, 20))
        let night = NotificationPlanner(calendar: Self.calendar, now: Self.date(2027, 6, 10, 21, 20))

        #expect(plan(eras: [Self.current], ledger: .new(now: Self.now), planner: afternoon).first?.date == Self.date(2027, 6, 10, 15, 35))
        #expect(plan(eras: [Self.current], ledger: .new(now: Self.now), planner: night).first?.date == Self.date(2027, 6, 11, 10))
    }

    @Test func theFirstPlaylistKeepsToOneADay() throws {
        var ledger = NotificationLedger.new(now: Self.now)
        ledger.delivered = [.init(key: "onThisDay:2027-06-10", date: Self.date(2027, 6, 10, 8))]

        #expect(plan(eras: [Self.current], ledger: ledger).first?.date == Self.date(2027, 6, 11, 10))
    }

    @Test func theFirstPlaylistNeedsSongsAndAnEraThatIsNotAnUnfinishedTrip() {
        let going = Self.trip(lastPhoto: Self.date(2027, 6, 9, 18))
        let silent = Self.trip("silent", songs: 0)

        #expect(plan(eras: [going, silent], ledger: .new(now: Self.now)).isEmpty)
    }

    @Test func theFirstPlaylistsTripIsNotAnnouncedAgain() {
        var ledger = NotificationLedger.new(now: Self.now)
        #expect(plan(eras: [Self.trip()], ledger: ledger).map(\.key) == ["firstPlaylist:trip"])

        ledger.scheduled = [.init(key: "firstPlaylist:trip", date: Self.date(2027, 6, 10, 8))]
        ledger.settle(now: Self.now)
        #expect(!ledger.awaitsFirstPlaylist)
        #expect(plan(eras: [Self.trip()], ledger: ledger).isEmpty)
    }

    @Test func peopleAlreadyUsingCaffyGetNoFirstPlaylist() throws {
        // A ledger saved before these fields were added.
        let old = Data(#"{"firstUsed":800000000,"delivered":[],"scheduled":[],"opened":{"now":800000100}}"#.utf8)
        let ledger = try JSONDecoder().decode(NotificationLedger.self, from: old)

        #expect(ledger.opened.count == 1)
        #expect(plan(eras: [Self.current], ledger: ledger).isEmpty)
    }

    // MARK: - On this day

    @Test func onThisDayArrivesAtTheUsualPhotoHour() throws {
        let planned = try #require(plan(memories: [Self.memory(Self.date(2026, 6, 12, 15))], usualHour: 16).first)

        #expect(planned.key == "onThisDay:2027-06-12")
        #expect(planned.eraID == "old")
        #expect(planned.date == Self.date(2027, 6, 12, 16))
        #expect(planned.title == "A year ago today")
        #expect(planned.body == "You were in Porto, playing Song by Artist.")
    }

    @Test func theUsualHourIsKeptToTheDaytime() throws {
        let early = try #require(plan(memories: [Self.memory(Self.date(2026, 6, 12))], usualHour: 6).first)
        let late = try #require(plan(memories: [Self.memory(Self.date(2026, 6, 12))], usualHour: 23).first)

        #expect(early.date == Self.date(2027, 6, 12, 10))
        #expect(late.date == Self.date(2027, 6, 12, 20))
    }

    @Test func onThisDayIsSpacedOut() {
        let memories = (12...16).map { Self.memory(Self.date(2026, 6, $0)) }

        #expect(plan(memories: memories).map(\.key) == ["onThisDay:2027-06-12", "onThisDay:2027-06-15"])
    }

    @Test func onThisDayPrefersTheMostRecentYear() throws {
        let planned = try #require(plan(memories: [
            Self.memory(Self.date(2024, 6, 12), era: "2024"),
            Self.memory(Self.date(2026, 6, 12), era: "2026")
        ]).first)

        #expect(planned.eraID == "2026")
        #expect(planned.title == "A year ago today")
    }

    @Test func onThisDayPrefersTheEraOpenedMost() throws {
        var favourite = Self.memory(Self.date(2024, 6, 12), era: "favourite")
        favourite.openCount = 3

        let planned = try #require(plan(memories: [Self.memory(Self.date(2026, 6, 12), era: "recent"), favourite]).first)

        #expect(planned.eraID == "favourite")
    }

    @Test func onThisDayCountsTheYears() throws {
        let planned = try #require(plan(memories: [Self.memory(Self.date(2024, 6, 12), place: nil)]).first)

        #expect(planned.title == "3 years ago today")
        #expect(planned.body == "You were playing Song by Artist.")
    }

    @Test func onThisDayGivesWayToEras() {
        let planned = plan(eras: [Self.trip()], memories: [Self.memory(Self.date(2026, 6, 10, 8))], usualHour: 20)

        #expect(planned.map(\.key) == ["newTrip:trip"])
    }

    @Test func todaysPhotosAreNotMemories() {
        #expect(plan(memories: [Self.memory(Self.date(2027, 6, 12))]).isEmpty)
    }

    // MARK: - Helpers

    @Test func theUsualHourIsTheMostCommonOne() {
        let dates = [Self.date(2027, 1, 1, 9), Self.date(2027, 1, 2, 17), Self.date(2027, 1, 3, 17)]

        #expect(Self.planner.usualHour(of: dates) == 17)
        #expect(Self.planner.usualHour(of: []) == NotificationPlanner.defaultHour)
    }

    @Test func settlingCountsPastNotificationsAsSentAndForgetsOldOnes() {
        var ledger = Self.ledger
        ledger.delivered = [.init(key: "ancient", date: Self.date(2027, 1, 1))]
        ledger.scheduled = [
            .init(key: "past", date: Self.date(2027, 6, 9, 19, 30)),
            .init(key: "future", date: Self.date(2027, 6, 10, 19, 30))
        ]

        ledger.settle(now: Self.now)

        #expect(ledger.delivered.map(\.key) == ["past"])
        #expect(ledger.scheduled.isEmpty)
    }

    @Test func copyUsesSingularsForOne() {
        #expect(NotificationCopy.newTripBody(songs: 1, days: 1) == "1 song from that day, with your photos.")
        #expect(NotificationCopy.eraClosedBody(songs: 1) == "That chapter's closed. Here's what it sounded like: 1 song.")
    }
}
