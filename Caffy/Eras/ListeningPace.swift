import Foundation

/// How much the user listens on an ordinary day at home, to tell a quiet or a
/// loud era by. An era is only ever compared with the user's own average.
///
/// Only plays Caffy saw happen count, and only the time since the first of
/// them. Seeded plays are one per song, however often it was played (see
/// `ListeningEvent.isSeeded`), so they say nothing about how much was played.
nonisolated struct ListeningPace: Sendable {
    /// When each play at home started, oldest first.
    private let plays: [Date]
    /// From the first day with a play Caffy saw, to now.
    private let recorded: DateInterval
    /// The days spent on trips, oldest first, with none counted twice.
    private let tripDays: [DateInterval]
    private let config: EraBuildConfig

    /// `nil` when Caffy hasn't seen any plays. `plays` and `tripDays` must be
    /// sorted by start.
    init?(plays: [ListeningEvent], tripDays: [DateInterval], now: Date, calendar: Calendar, config: EraBuildConfig) {
        let observed = plays.filter { !$0.isSeeded }.map(\.interval.start)
        guard let first = observed.first else { return nil }
        let start = calendar.startOfDay(for: first)
        guard start < now else { return nil }
        recorded = DateInterval(start: start, end: now)
        self.config = config

        var merged: [DateInterval] = []
        for trip in tripDays {
            if let last = merged.last, trip.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, trip.end))
            } else {
                merged.append(trip)
            }
        }
        self.tripDays = merged
        self.plays = observed.filter { play in
            play < now && !merged.contains { $0.start <= play && play < $0.end }
        }
    }

    /// Plays per day at home during `interval`, as a multiple of plays per day
    /// at home the rest of the time, or `nil` when there's too little recorded
    /// time, or too few plays, to compare.
    func pace(in interval: DateInterval) -> Double? {
        guard let era = recorded.intersection(with: interval) else { return nil }
        let eraTime = timeAtHome(in: era)
        let usualTime = timeAtHome(in: recorded) - eraTime
        guard eraTime >= config.paceMinEraTime, usualTime >= config.paceMinUsualTime else { return nil }

        let eraPlays = plays.count { era.start <= $0 && $0 < era.end }
        let usualPlays = plays.count - eraPlays
        guard usualPlays >= config.musicMinPlays else { return nil }
        return (Double(eraPlays) / eraTime) / (Double(usualPlays) / usualTime)
    }

    private func timeAtHome(in interval: DateInterval) -> TimeInterval {
        tripDays.reduce(interval.duration) { $0 - (interval.intersection(with: $1)?.duration ?? 0) }
    }
}
