import Observation

/// Whether the profile is open. Shared from `ContentView`, so what it covers
/// can stop moving (see `GenreRiverView`).
@Observable
final class ProfilePresenter {
    var isOpen = false
}
