import Observation

/// Which era's card is open over the app. Shared from `ContentView`, so the
/// card can sit above the tab bar and draw past its own top edge, which a
/// system sheet can't.
@Observable
final class EraPresenter {
    /// The era whose card is open, if any.
    private(set) var era: Era?

    func present(_ era: Era) {
        self.era = era
        // So a notification never announces an era the user has seen, and
        // Rediscover and "on this day" lean toward the eras opened most.
        EraNotifications.noteOpened(era)
        EraVisits.noteOpened(era.eraID)
    }

    func dismiss() {
        era = nil
    }
}
