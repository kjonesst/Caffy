import SwiftUI

/// Tells a real return to Caffy from a moment's interruption.
///
/// Control Center, a notification or a system alert makes the scene inactive
/// and then active again, just as leaving for another app does. Nothing Caffy
/// reads has changed after those, so they shouldn't set off a refresh.
nonisolated struct TimeAway {
    /// Being inactive this long counts as away, even without going to the
    /// background: on iPad, Caffy can sit beside Music the whole time.
    static let longInterruption: TimeInterval = 60

    private var leftAt: Date?
    private var wentToBackground = false

    /// Call this for every change of the scene's phase. Returns whether the
    /// user has just come back from being away. Launching doesn't count.
    mutating func phaseChanged(from old: ScenePhase, to new: ScenePhase, at now: Date = .now) -> Bool {
        if old == .active { leftAt = now }
        switch new {
        case .background:
            wentToBackground = true
            return false
        case .active:
            let wasLong = leftAt.map { now.timeIntervalSince($0) >= Self.longInterruption } ?? false
            defer { self = TimeAway() }
            return wentToBackground || wasLong
        default:
            return false
        }
    }
}
