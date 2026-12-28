import MusicKit
import Photos
import UserNotifications

/// The system calls behind `PermissionsManager`.
///
/// Like `ListeningSource`, this is a protocol so the real system
/// calls can be swapped for fixed answers in previews.
protocol PermissionsClient {
    func musicStatus() -> MusicAccess
    func requestMusic() async -> MusicAccess
    func libraryAccess() async -> MusicLibraryAccess
    func photoStatus() -> PhotoAccess
    func requestPhotos() async -> PhotoAccess
    func notificationStatus() async -> NotificationAccess
    func requestNotifications() async -> NotificationAccess
}

/// The real thing: MusicKit, the Photos framework and User Notifications. Nothing here asks for
/// location; places come from photo metadata (`PHAsset.location`).
struct LivePermissionsClient: PermissionsClient {
    func musicStatus() -> MusicAccess {
        MusicAccess(MusicAuthorization.currentStatus)
    }

    func requestMusic() async -> MusicAccess {
        MusicAccess(await MusicAuthorization.request())
    }

    func libraryAccess() async -> MusicLibraryAccess {
        // Needs the MusicKit developer token, which the App ID's MusicKit
        // service provides. With it, this only fails when the check itself
        // can't run, such as offline (see docs/notes/musickit-findings.md).
        guard let subscription = try? await MusicSubscription.current else { return .unknown }
        guard subscription.canPlayCatalogContent else {
            return .needsSubscription(canSubscribe: subscription.canBecomeSubscriber)
        }
        return subscription.hasCloudLibraryEnabled ? .canAddToLibrary : .syncLibraryOff
    }

    func photoStatus() -> PhotoAccess {
        PhotoAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    func requestPhotos() async -> PhotoAccess {
        PhotoAccess(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    func notificationStatus() async -> NotificationAccess {
        NotificationAccess(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
    }

    func requestNotifications() async -> NotificationAccess {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: EraNotifications.authorizationOptions)
        // Read back rather than taken from the answer, so a prompt that
        // couldn't show still counts as not asked.
        return await notificationStatus()
    }
}

private extension MusicAccess {
    init(_ status: MusicAuthorization.Status) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .authorized: self = .authorized
        case .restricted: self = .restricted
        case .denied: self = .denied
        @unknown default: self = .denied
        }
    }
}

private extension PhotoAccess {
    init(_ status: PHAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .authorized: self = .full
        case .limited: self = .limited
        case .restricted: self = .restricted
        case .denied: self = .denied
        @unknown default: self = .denied
        }
    }
}

private extension NotificationAccess {
    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .authorized, .provisional, .ephemeral: self = .allowed
        case .denied: self = .denied
        @unknown default: self = .denied
        }
    }
}

/// Fixed answers for previews and the DEBUG `-fakePermissions` argument.
/// A request moves from the "before" status to the "after" one, so tapping
/// Continue in a preview behaves like the real prompt.
struct PreviewPermissionsClient: PermissionsClient {
    var music = MusicAccess.notDetermined
    var musicAfterRequest = MusicAccess.authorized
    var library = MusicLibraryAccess.canAddToLibrary
    var photos = PhotoAccess.notDetermined
    var photosAfterRequest = PhotoAccess.full
    var notifications = NotificationAccess.notDetermined
    var notificationsAfterRequest = NotificationAccess.allowed

    func musicStatus() -> MusicAccess { music }
    func requestMusic() async -> MusicAccess { music == .notDetermined ? musicAfterRequest : music }
    func libraryAccess() async -> MusicLibraryAccess { library }
    func photoStatus() -> PhotoAccess { photos }
    func requestPhotos() async -> PhotoAccess { photos == .notDetermined ? photosAfterRequest : photos }
    func notificationStatus() async -> NotificationAccess { notifications }
    func requestNotifications() async -> NotificationAccess {
        notifications == .notDetermined ? notificationsAfterRequest : notifications
    }

    // Named outcomes, used by previews and `-fakePermissions <name>`.
    static let notAsked = PreviewPermissionsClient()
    static let allGranted = PreviewPermissionsClient(music: .authorized, photos: .full)
    static let noSubscription = PreviewPermissionsClient(music: .authorized, library: .needsSubscription(canSubscribe: true))
    static let syncLibraryOff = PreviewPermissionsClient(music: .authorized, library: .syncLibraryOff)
    static let subscriptionUnknown = PreviewPermissionsClient(music: .authorized, library: .unknown)
    static let musicDenied = PreviewPermissionsClient(music: .denied)
    static let musicRestricted = PreviewPermissionsClient(music: .restricted)
    static let photosFull = PreviewPermissionsClient(music: .authorized, photos: .full)
    static let photosLimited = PreviewPermissionsClient(music: .authorized, photos: .limited)
    static let photosDenied = PreviewPermissionsClient(music: .authorized, photos: .denied)
    static let photosRestricted = PreviewPermissionsClient(music: .authorized, photos: .restricted)
    static let photosOnly = PreviewPermissionsClient(music: .denied, photos: .full)
    static let nothingGranted = PreviewPermissionsClient(music: .denied, photos: .denied)
    static let notificationsAllowed = PreviewPermissionsClient(music: .authorized, photos: .full, notifications: .allowed)
    static let notificationsDenied = PreviewPermissionsClient(music: .authorized, photos: .full, notifications: .denied)

    static func preset(named name: String) -> PreviewPermissionsClient? {
        let presets: [String: PreviewPermissionsClient] = [
            "notAsked": notAsked,
            "allGranted": allGranted,
            "noSubscription": noSubscription,
            "syncLibraryOff": syncLibraryOff,
            "subscriptionUnknown": subscriptionUnknown,
            "musicDenied": musicDenied,
            "musicRestricted": musicRestricted,
            "photosFull": photosFull,
            "photosLimited": photosLimited,
            "photosDenied": photosDenied,
            "photosRestricted": photosRestricted,
            "photosOnly": photosOnly,
            "nothingGranted": nothingGranted,
            "notificationsAllowed": notificationsAllowed,
            "notificationsDenied": notificationsDenied
        ]
        return presets[name]
    }
}
