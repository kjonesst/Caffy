import SwiftUI

/// Step 7: allow notifications. A lock screen (`LockScreenScene`) stands
/// against the Photos step's sky and shows what one looks like before iOS asks,
/// since iOS only ever asks once.
///
/// "Not now" leaves that one prompt unused, so Caffy can still ask after the
/// first listen (see `EraNotifications.askIfDue`). Any answer can continue.
/// Photos skips this step when there would be nothing to notify about.
struct NotificationsStep: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(PermissionsManager.self) private var permissions
    @Environment(\.openURL) private var openURL

    private typealias Copy = OnboardingCopy.Notifications

    var body: some View {
        OnboardingLayout(
            title: Copy.title,
            message: Copy.message,
            sceneMinHeight: OnboardingStyle.visualMinHeight,
            leadsWithTitle: true,
            sceneLabel: LockScreenScene.label,
            primary: OnboardingAction(
                title: permissions.notifications == .notDetermined ? Copy.button : OnboardingCopy.Common.next,
                systemImage: "arrow.right",
                action: continueTapped
            ),
            secondary: secondary
        ) {
            if let status {
                OnboardingStatusCard(status: status)
                    .transition(.opacity)
            }
        }
        .animation(OnboardingStyle.statusAnimation, value: permissions.notifications)
    }

    private func continueTapped() {
        if permissions.notifications == .notDetermined {
            Task { await permissions.requestNotifications() }
        } else {
            model.next()
        }
    }

    private var status: OnboardingStatus? {
        switch permissions.notifications {
        case .notDetermined:
            nil
        case .allowed:
            OnboardingStatus(tone: .positive, symbol: "checkmark.circle.fill", title: Copy.allowedTitle, detail: Copy.allowedDetail)
        case .denied:
            OnboardingStatus(tone: .caution, symbol: "bell.slash", title: Copy.deniedTitle, detail: Copy.deniedDetail)
        }
    }

    private var secondary: OnboardingAction? {
        switch permissions.notifications {
        case .notDetermined:
            OnboardingAction(title: Copy.notNow, hint: Copy.notNowHint) { model.next() }
        case .allowed:
            nil
        case .denied:
            OnboardingAction(
                title: OnboardingCopy.Common.openSettings,
                systemImage: "gear",
                hint: OnboardingCopy.Common.openSettingsHint
            ) {
                openURL(PermissionsManager.notificationSettingsURL)
            }
        }
    }
}

// MARK: - Previews

private func notificationsPreview(_ client: PreviewPermissionsClient) -> some View {
    OnboardingView(startingAt: .notifications)
        .environment(PermissionsManager(client: client))
}

#Preview("Not asked yet", traits: .onboarding) {
    notificationsPreview(.allGranted)
}

#Preview("Allowed", traits: .onboarding) {
    notificationsPreview(.notificationsAllowed)
}

#Preview("Denied", traits: .onboarding) {
    notificationsPreview(.notificationsDenied)
}

#Preview("Not asked yet, dark", traits: .onboarding) {
    notificationsPreview(.allGranted)
        .preferredColorScheme(.dark)
}

#Preview("Denied, dark, largest text", traits: .onboarding) {
    notificationsPreview(.notificationsDenied)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}
