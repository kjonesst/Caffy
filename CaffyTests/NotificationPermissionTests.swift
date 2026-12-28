import Testing
@testable import Caffy

/// Asking for notifications in onboarding, and when that step is worth showing.
@MainActor
struct NotificationPermissionTests {
    @Test func askingTurnsThemOn() async {
        let permissions = PermissionsManager(client: PreviewPermissionsClient.allGranted)
        await permissions.refresh()
        #expect(permissions.notifications == .notDetermined)
        await permissions.requestNotifications()
        #expect(permissions.notifications == .allowed)
        #expect(!permissions.isRequestingNotifications)
    }

    @Test func aNoIsRemembered() async {
        let client = PreviewPermissionsClient(music: .authorized, photos: .full, notificationsAfterRequest: .denied)
        let permissions = PermissionsManager(client: client)
        await permissions.requestNotifications()
        #expect(permissions.notifications == .denied)
    }

    @Test func refreshPicksUpAChangeInSettings() async {
        let permissions = PermissionsManager(client: PreviewPermissionsClient.notificationsDenied)
        await permissions.refresh()
        #expect(permissions.notifications == .denied)
    }

    /// Without photos or a usable Apple Music there'd be nothing to notify about.
    @Test func erasNeedPhotosAndMusic() async {
        func canMakeEras(_ client: PreviewPermissionsClient) async -> Bool {
            let permissions = PermissionsManager(client: client)
            await permissions.refresh()
            return permissions.canMakeEras
        }
        #expect(await canMakeEras(.allGranted))
        #expect(await canMakeEras(.photosLimited))
        #expect(await !canMakeEras(.photosDenied))
        #expect(await !canMakeEras(.photosOnly))
        #expect(await !canMakeEras(PreviewPermissionsClient(music: .authorized, library: .needsSubscription(canSubscribe: true), photos: .full)))
    }
}
