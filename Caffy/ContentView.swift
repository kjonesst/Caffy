import os
import SwiftData
import SwiftUI

/// The app's root view: Home and Library, with Caffy's floating controls on top.
struct ContentView: View {
    /// The SwiftData context provided by `.modelContainer` in `CaffyApp`.
    @Environment(\.modelContext) private var modelContext
    @Environment(PermissionsManager.self) private var permissions
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: AppTab = .home
    /// Keeps eras in step with the photo library, once Caffy may read it.
    @State private var librarySync: LibrarySync?
    /// Publishes era playlists when a listen button is tapped. Shared, so
    /// a card and its sheet show the same publishing state.
    @State private var eraPublisher: EraPublisher?
    /// The era card open over everything, if any.
    @State private var eraPresenter = EraPresenter()

    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "sync")

    var body: some View {
        // The system tab bar is hidden in favour of `FloatingTabBar`, but
        // `TabView` still keeps each tab's scroll position when switching.
        TabView(selection: $selectedTab) {
            HomeView()
                .tag(AppTab.home)
                .toolbarVisibility(.hidden, for: .tabBar)
            LibraryView()
                .tag(AppTab.library)
                .toolbarVisibility(.hidden, for: .tabBar)
        }
        .overlay(alignment: .bottom) {
            FloatingTabBar(selection: $selectedTab)
                .padding(.bottom, 4)
        }
        .overlay(alignment: .topTrailing) {
            ProfileButton()
                .padding(.trailing, 14)
                .padding(.top, 4)
        }
        // While an era's card is open, VoiceOver reads only the card.
        .accessibilityHidden(eraPresenter.era != nil)
        // Above the floating controls, so the card covers them as a sheet would.
        .overlay {
            EraCardOverlay()
        }
        .tint(Theme.ink)
        .environment(librarySync)
        .environment(eraPublisher)
        .environment(eraPresenter)
        // `.task` runs async work when the view appears, and cancels it if
        // the view goes away first.
        .task {
            if eraPublisher == nil {
                eraPublisher = EraPublisher.live(context: modelContext)
            }
            // Eras first: asking Apple Music about each published playlist
            // takes a while, and the songs it finds can arrive a moment
            // after the eras do. (`showEras` returns once the first sync is
            // saved; the photo library is then watched in the background.)
            await showEras()
            await eraPublisher?.refreshAppleMusicAdditions(music: permissions.music)
        }
        // Photo access granted later, say from Settings: switch to the real library.
        .onChange(of: permissions.photos) { _, access in
            if access.isGranted {
                Task { await showEras() }
            }
        }
        // The user may have changed access in Settings while away, and has
        // probably listened to something. Each read of the music library
        // narrows down when those plays happened, so record on every return,
        // and sync if anything new was played or the last sync failed.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await permissions.refresh() }
                // Songs added to Caffy's playlists in Apple Music while away.
                Task { await eraPublisher?.refreshAppleMusicAdditions(music: permissions.music) }
                Task {
                    guard let librarySync else { return }
                    let newPlays = await librarySync.recordListening()?.newPlays ?? 0
                    guard newPlays > 0 || librarySync.lastSyncFailed else {
                        // Eras made offline may be missing their places.
                        librarySync.retryNamingEras()
                        return
                    }
                    await librarySync.sync()
                }
            }
        }
    }

    /// With photo access, syncs the real library (and keeps syncing as it
    /// changes). Without it, shows the sample eras instead.
    private func showEras() async {
        if permissions.photos.isGranted {
            let sync = librarySync ?? LibrarySync.live(context: modelContext)
            librarySync = sync
            switch await sync.sync() {
            case .synced, .queued, .failed:
                // After a failure too (Home shows a notice), so the next
                // change to the photo library tries again.
                await sync.observeLibraryChanges()
                return
            case .noAccess:
                // PhotoKit disagrees with the app's permission state (DEBUG's
                // `-fakePermissions` can do this), so fall back to samples.
                break
            }
        }
        await loadSampleDataIfNeeded()
    }

    /// Adds example eras when there are none yet, so the app has something to
    /// show before photo access is granted.
    private func loadSampleDataIfNeeded() async {
        do {
            try await SampleData.insertIfNeeded(into: modelContext)
        } catch {
            Self.logger.error("Loading sample data failed: \(String(describing: error), privacy: .public)")
        }
    }
}

#Preview(traits: .sampleData) {
    ContentView()
        .environment(PermissionsManager(client: PreviewPermissionsClient.nothingGranted))
}
