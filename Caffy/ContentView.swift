import os
import SwiftData
import SwiftUI

/// The app's root view: Home and Library, with Caffy's floating controls on top.
struct ContentView: View {
    /// The SwiftData context provided by `.modelContainer` in `CaffyApp`.
    @Environment(\.modelContext) private var modelContext
    @Environment(PermissionsManager.self) private var permissions
    /// `nil` in previews.
    @Environment(AppDatabase.self) private var database: AppDatabase?
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: AppTab = .home
    /// Keeps eras in step with the photo library, once Caffy may read it.
    @State private var librarySync: LibrarySync?
    /// Publishes era playlists when a listen button is tapped. Shared, so
    /// a card and its sheet show the same publishing state.
    @State private var eraPublisher: EraPublisher?
    /// The era card open over everything, if any.
    @State private var eraPresenter = EraPresenter()
    /// The card saying which genre each colour of the river is, if open.
    @State private var riverKey = RiverKeyPresenter()
    /// Whether the profile is open.
    @State private var profile = ProfilePresenter()
    /// Rediscover's requests to scroll Home to an era.
    @State private var rediscovery = Rediscovery()
    /// Backs the listening history up to iCloud Drive, and restores it.
    @State private var historyBackups: HistoryBackupStore?
    /// Tells coming back to Caffy from closing Control Center and the like.
    @State private var timeAway = TimeAway()
    /// Says which era a tapped notification is about.
    @State private var notificationRouter = NotificationRouter.shared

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
        // Without Apple Music, the tabs' eras are skeletons under this prompt.
        // Below the tab bar and profile button, which stay usable.
        .overlay {
            if permissions.isMusicLocked {
                AppleMusicRequiredPrompt()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: permissions.isMusicLocked)
        .overlay(alignment: .bottom) {
            FloatingTabBar(selection: $selectedTab)
                .controlUnderRiverKey()
                .padding(.bottom, 4)
        }
        .overlay(alignment: .topTrailing) {
            // The circle sits 20pt in from the edge and 10pt down, as before;
            // its tap area fills the rest.
            ProfileButton()
                .controlUnderRiverKey()
                .padding(.trailing, 12)
                .padding(.top, 2)
        }
        // While a card is open, VoiceOver reads only the card.
        .accessibilityHidden(eraPresenter.era != nil || riverKey.isOpen)
        .overlay {
            RiverKeyOverlay(selectedTab: selectedTab)
        }
        // Above the floating controls, so the card covers them as a sheet would.
        .overlay {
            EraCardOverlay()
        }
        .tint(Theme.ink)
        .environment(librarySync)
        .environment(eraPublisher)
        .environment(eraPresenter)
        .environment(riverKey)
        .environment(profile)
        .environment(rediscovery)
        .environment(historyBackups)
        // Restored plays can give moments songs, so the eras are rebuilt.
        .onChange(of: historyBackups?.restores) { _, restores in
            if (restores ?? 0) > 0 { Task { await librarySync?.sync() } }
        }
        // Rediscover from the Library: switch to Home, which then scrolls.
        .onChange(of: rediscovery.request) { _, request in
            if request != nil { selectedTab = .home }
        }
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
            await planNotifications()
            if historyBackups == nil {
                historyBackups = HistoryBackupStore(container: modelContext.container)
            }
            // Home only shows the offer until it's dismissed, so after that
            // there's no need to read iCloud Drive at every launch. The
            // profile still looks when it opens.
            if historyBackups?.offerDismissed == false {
                await historyBackups?.lookForOffer()
            }
            await historyBackups?.backUpIfDue()
            await eraPublisher?.refreshAppleMusicAdditions(music: permissions.music)
        }
        // The subscription is only known once checked, so check at launch
        // too, beside the first sync rather than before it.
        .task { await permissions.refresh() }
        // Apple Music just became usable: find the eras' songs now.
        .onChange(of: permissions.isMusicLocked) { wasLocked, isLocked in
            if wasLocked && !isLocked {
                Task {
                    await librarySync?.sync()
                    await planNotifications()
                }
            }
        }
        // The subscription lapsed or came back, or was just checked. Without
        // one, nothing may be sent about eras that are now locked.
        .onChange(of: permissions.library) {
            Task { await planNotifications() }
        }
        // A tapped notification opens its era's card.
        .onChange(of: notificationRouter.pendingEraID, initial: true) { _, eraID in
            openEra(fromNotification: eraID)
        }
        // Photo access granted later, say from Settings: switch to the real library.
        .onChange(of: permissions.photos) { _, access in
            if access.isGranted {
                Task { await showEras() }
            }
        }
        // The user may have changed access in Settings while away, and has
        // probably listened to something.
        .onChange(of: scenePhase) { old, phase in
            // Leaving: plan notifications around the eras just opened.
            if phase == .background {
                Task { await planNotifications() }
                // About once a day, as the user leaves.
                Task { await historyBackups?.backUpIfDue() }
            }
            guard timeAway.phaseChanged(from: old, to: phase) else { return }
            Task { await permissions.refresh() }
            // Songs added to Caffy's playlists in Apple Music while away.
            Task { await eraPublisher?.refreshAdditionsOnReturn(music: permissions.music) }
            Task {
                // Back from the first listen: ask for notifications now.
                _ = await EraNotifications.askIfDue()
                await librarySync?.catchUp()
                await planNotifications()
            }
        }
    }

    private func planNotifications() async {
        await EraNotifications.replan(context: modelContext, sync: librarySync, permissions: permissions)
    }

    /// Opens the era a tapped notification is about, if it's still there.
    private func openEra(fromNotification eraID: String?) {
        guard let eraID else { return }
        notificationRouter.pendingEraID = nil
        let descriptor = FetchDescriptor<Era>(predicate: #Predicate { $0.eraID == eraID })
        if let era = try? modelContext.fetch(descriptor).first {
            eraPresenter.present(era)
        }
    }

    /// With photo access, syncs the real library (and keeps syncing as it
    /// changes). Without it, shows the sample eras instead.
    private func showEras() async {
        if permissions.photos.isGranted {
            // Usually already started by onboarding's last step on a first run.
            let sync = librarySync ?? database?.librarySync() ?? LibrarySync.live(context: modelContext)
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
