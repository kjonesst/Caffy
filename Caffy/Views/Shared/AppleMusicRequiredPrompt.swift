import MusicKit
import SwiftUI

/// Shown over Home and Library while Apple Music isn't connected, or there's
/// no subscription (see `MusicGate`). It says Caffy needs an active Apple
/// Music subscription, and offers the one step that fixes it from here.
///
/// It covers the era skeletons, so they can't be tapped, but sits below the
/// tab bar and profile button, which stay usable.
struct AppleMusicRequiredPrompt: View {
    @Environment(PermissionsManager.self) private var permissions
    @Environment(\.openURL) private var openURL

    /// Shows Apple Music's own subscription offer.
    @State private var isShowingOffer = false

    var body: some View {
        ZStack {
            // Dims the skeletons and takes their taps.
            Theme.paper.opacity(0.55)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture {}
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "music.note")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Theme.onRecordRed)
                    .frame(width: 52, height: 52)
                    .sticker(Theme.sunsetMustard, radius: 26, stroke: Theme.Stroke.thin)
                    .accessibilityHidden(true)

                Text("Caffy needs Apple Music")
                    .font(Theme.displayMD)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                Text("You'll need an active Apple Music subscription to keep using Caffy. Your eras will appear here once it's connected.")
                    .font(Theme.callout)
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)

                if let note {
                    Text(note)
                        .font(Theme.label)
                        .foregroundStyle(Theme.redText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let action {
                    Button(action: action.run) {
                        Label(action.title, systemImage: action.symbol)
                            .font(Theme.button)
                            .foregroundStyle(Theme.onRecordRed)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.sticker())
                    .disabled(permissions.isRequestingMusic)
                    .accessibilityHint(action.hint ?? "")
                    .padding(.top, 4)
                }
            }
            .padding(Theme.Space.s6)
            .sticker(Theme.card, radius: Theme.Radius.lg)
            .frame(maxWidth: 380)
            .padding(.horizontal, 24)
        }
        .musicSubscriptionOffer(isPresented: $isShowingOffer)
        .onChange(of: isShowingOffer) { _, isShowing in
            // Subscribed, or not: check again once Apple Music's sheet closes.
            if !isShowing { Task { await permissions.refresh() } }
        }
    }

    private struct Action {
        let title: LocalizedStringKey
        let symbol: String
        var hint: LocalizedStringKey?
        let run: () -> Void
    }

    /// The step that fixes it from here, if there is one.
    private var action: Action? {
        switch permissions.music {
        case .notDetermined:
            return Action(title: "Connect Apple Music", symbol: "music.note") {
                Task { await permissions.requestMusic() }
            }
        case .denied:
            return Action(title: "Open Settings", symbol: "gear", hint: "Opens Caffy's page in the Settings app") {
                openURL(PermissionsManager.settingsURL)
            }
        case .restricted:
            return nil
        case .authorized:
            guard case .needsSubscription(canSubscribe: true) = permissions.library else { return nil }
            return Action(title: "Try Apple Music", symbol: "arrow.right") {
                isShowingOffer = true
            }
        }
    }

    /// Why there's no button, where the user can't fix it from Caffy.
    private var note: LocalizedStringKey? {
        switch permissions.music {
        case .restricted:
            return "This iPhone doesn't let apps use Apple Music, for example because of Screen Time."
        case .authorized:
            if case .needsSubscription(canSubscribe: false) = permissions.library {
                return "Apple Music isn't available on this account."
            }
            return nil
        default:
            return nil
        }
    }
}

private func promptPreview(_ client: PreviewPermissionsClient) -> some View {
    let permissions = PermissionsManager(client: client)
    return AppleMusicRequiredPrompt()
        .background(Theme.paper)
        .environment(permissions)
        // The subscription is only known once checked.
        .task { await permissions.refresh() }
}

#Preview("No subscription") {
    promptPreview(.noSubscription)
}

#Preview("Not asked") {
    promptPreview(.notAsked)
}

#Preview("Denied") {
    promptPreview(.musicDenied)
}

#Preview("Restricted") {
    promptPreview(.musicRestricted)
}
