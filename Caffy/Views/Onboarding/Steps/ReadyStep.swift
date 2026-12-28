import SwiftUI

/// Step 8: confirms what was set up. With both permissions it starts the
/// first sync and shows Caffy building the first collage, which the era
/// reveal carries on from (see `EraReveal`); otherwise it explains what's
/// missing and where to turn it on. Notifications aren't on the checklist:
/// Caffy works just as well without them.
struct ReadyStep: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(PermissionsManager.self) private var permissions
    @Environment(\.openURL) private var openURL
    /// Both `nil` in previews.
    @Environment(EraReveal.self) private var reveal: EraReveal?
    @Environment(AppDatabase.self) private var database: AppDatabase?
    /// The burst has had its moment, so the text can come in.
    @State private var burstUnderway = false

    private typealias Copy = OnboardingCopy.Ready

    /// Only the collage holds the text back.
    private var textRevealed: Bool { burstUnderway || scene != nil }

    /// `nil` when everything is on, which shows the collage instead.
    private var scene: OnboardingScene? { OnboardingScene(step: .ready, permissions: permissions) }

    private enum Outcome {
        case everything
        case musicOnly
        case photosOnly
        case nothing
    }

    private var outcome: Outcome {
        switch (permissions.music == .authorized, permissions.photos.isGranted) {
        case (true, true): .everything
        case (true, false): .musicOnly
        case (false, true): .photosOnly
        case (false, false): .nothing
        }
    }

    var body: some View {
        OnboardingLayout(
            title: title,
            message: message,
            visualStyle: scene == nil ? .inset : .scene,
            visualMinHeight: scene == nil ? OnboardingStyle.heroMinHeight : OnboardingStyle.visualMinHeight,
            copyRevealed: textRevealed,
            primary: OnboardingAction(title: Copy.button, systemImage: "arrow.right", action: model.finish),
            secondary: secondary
        ) {
            BuildingCollageVisual(captionRevealed: burstUnderway) { burstUnderway = true }
        } content: {
            ReadyChecklist(items: checklist)
                .revealed(textRevealed, delay: 0.16)
        }
        // Again when the user comes back from Settings with everything on.
        .task(id: outcome) {
            if outcome == .everything, let database { reveal?.loadEras(in: database) }
        }
    }

    private var title: LocalizedStringResource {
        switch outcome {
        case .everything: Copy.allTitle
        case .musicOnly: Copy.musicOnlyTitle
        case .photosOnly: Copy.photosOnlyTitle
        case .nothing: Copy.noneTitle
        }
    }

    private var message: LocalizedStringResource {
        switch outcome {
        case .everything: Copy.allMessage
        case .musicOnly: Copy.musicOnlyMessage
        case .photosOnly: Copy.photosOnlyMessage
        case .nothing: Copy.noneMessage
        }
    }

    /// Settings, for whatever is still off.
    private var secondary: OnboardingAction? {
        guard outcome != .everything else { return nil }
        return OnboardingAction(
            title: OnboardingCopy.Common.openSettings,
            systemImage: "gear",
            hint: OnboardingCopy.Common.openSettingsHint
        ) {
            openURL(PermissionsManager.settingsURL)
        }
    }

    private var checklist: [ReadyChecklist.Item] {
        let music: ReadyChecklist.Item = switch (permissions.music, permissions.library) {
        case (.authorized, .needsSubscription):
            .init(id: "music", tone: .neutral, label: Copy.musicNeedsSubscription)
        case (.authorized, .syncLibraryOff):
            .init(id: "music", tone: .neutral, label: Copy.musicSyncOff)
        case (.authorized, _):
            .init(id: "music", tone: .positive, label: Copy.musicConnected)
        default:
            .init(id: "music", tone: nil, label: Copy.musicOff)
        }

        let photos: ReadyChecklist.Item = switch permissions.photos {
        case .full: .init(id: "photos", tone: .positive, label: Copy.photosAll)
        case .limited: .init(id: "photos", tone: .positive, label: Copy.photosSelected)
        default: .init(id: "photos", tone: nil, label: Copy.photosOff)
        }

        return [music, photos]
    }
}

// MARK: - Building state

/// The memory burst, with a line underneath stepping through what Caffy is
/// doing. The sync doesn't say how far it is, so the stages are timed.
private struct BuildingCollageVisual: View {
    let captionRevealed: Bool
    /// The burst has been playing long enough for the text to join it.
    let onBurstUnderway: () -> Void

    @State private var stage = 0
    /// The paper has slid up over the last scene.
    @State private var paperLanded = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.caffySplashActive) private var splashActive
    @Environment(\.topCovers) private var topCovers
    /// `nil` in previews.
    @Environment(EraReveal.self) private var reveal: EraReveal?

    private typealias Copy = OnboardingCopy.Ready
    private static let stageDuration = 1.8

    var body: some View {
        VStack(spacing: BuildingCaption.spacing) {
            // The chart's covers, as on Welcome, even when onboarding is
            // replayed and there are eras with covers of their own.
            MemoryBurst(
                photo: StarterPhoto.sunset,
                artwork: topCovers[0].image,
                tipArtwork: topCovers.dropFirst().map(\.image),
                replaysOnTap: false
            )
            // Waits for the paper as it would for the launch splash, so none
            // of the burst plays before anyone can see it.
            .environment(\.caffySplashActive, splashActive || !paperLanded)
            // The era reveal's burst starts exactly here.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reveal?.burstFrame = $0 }

            BuildingCaption(stage: stage)
                .revealed(captionRevealed)
                .padding(.bottom, 8)
        }
        // VoiceOver hears one steady description, not every stage change.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Copy.building))
        .task {
            // With Reduce Motion no paper slides and the burst stands still, so
            // it all fades in together.
            if !reduceMotion { try? await Task.sleep(for: .seconds(OnboardingStyle.paperLandedDelay)) }
            guard !Task.isCancelled else { return }
            paperLanded = true
            if !reduceMotion { try? await Task.sleep(for: .seconds(OnboardingStyle.burstLeadDelay)) }
            guard !Task.isCancelled else { return }
            onBurstUnderway()
            for next in Copy.buildingStages.indices.dropFirst() {
                try? await Task.sleep(for: .seconds(Self.stageDuration))
                guard !Task.isCancelled else { return }
                stage = next
            }
        }
    }
}

/// What Caffy is doing, under the burst.
struct BuildingCaption: View {
    /// Which of `OnboardingCopy.Ready.buildingStages` to show.
    let stage: Int

    /// Between the burst and this.
    static let spacing = 10.0

    @Environment(\.colorScheme) private var colorScheme

    private typealias Copy = OnboardingCopy.Ready

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        VStack(spacing: 6) {
            Text(Copy.building)
                .font(Theme.caption)
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(palette.title)

            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                // A cross-fade between stages, which is calm enough to
                // keep under Reduce Motion.
                Text(Copy.buildingStages[stage])
                    .id(stage)
                    .transition(.opacity)
            }
            .font(Theme.caption)
            .foregroundStyle(palette.body)
            .animation(.easeInOut(duration: 0.4), value: stage)
        }
    }
}

// MARK: - Checklist

/// What's on and what isn't, one row per permission.
private struct ReadyChecklist: View {
    struct Item: Identifiable {
        let id: String
        /// `nil` means off.
        let tone: OnboardingTone?
        let label: LocalizedStringResource
    }

    let items: [Item]

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        VStack(alignment: .leading, spacing: 12) {
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: symbol(for: item.tone))
                        .foregroundStyle(item.tone?.color(in: palette) ?? palette.body)
                        .accessibilityHidden(true)
                    Text(item.label)
                        .foregroundStyle(item.tone == nil ? palette.body : palette.title)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Theme.text(OnboardingStyle.pointDetailSize + 1, weight: .medium, relativeTo: .body))
                .accessibilityElement(children: .combine)
                .accessibilityValue(Text(value(for: item.tone)))
            }
        }
        .padding(OnboardingStyle.statusCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sticker(palette.card, radius: OnboardingStyle.statusCardCorner, line: palette.line, shadow: palette.buttonShadow)
    }

    private func symbol(for tone: OnboardingTone?) -> String {
        switch tone {
        case .positive: "checkmark.circle.fill"
        case .neutral, .caution: "exclamationmark.circle.fill"
        case nil: "circle"
        }
    }

    private func value(for tone: OnboardingTone?) -> LocalizedStringResource {
        switch tone {
        case .positive: OnboardingCopy.Ready.itemOn
        case .neutral, .caution: OnboardingCopy.Ready.itemNeedsAttention
        case nil: OnboardingCopy.Ready.itemOff
        }
    }
}

// MARK: - Previews

private func readyPreview(_ client: PreviewPermissionsClient) -> some View {
    OnboardingView(startingAt: .ready)
        .environment(PermissionsManager(client: client))
}

#Preview("Everything", traits: .onboarding) {
    readyPreview(.allGranted)
}

#Preview("Everything, selected photos", traits: .onboarding) {
    readyPreview(.photosLimited)
}

#Preview("Everything, no subscription", traits: .onboarding) {
    readyPreview(PreviewPermissionsClient(music: .authorized, library: .needsSubscription(canSubscribe: true), photos: .full))
}

#Preview("Music only", traits: .onboarding) {
    readyPreview(.photosDenied)
}

#Preview("Photos only", traits: .onboarding) {
    readyPreview(.photosOnly)
}

#Preview("Nothing", traits: .onboarding) {
    readyPreview(.nothingGranted)
}

#Preview("Everything, dark, largest text", traits: .onboarding) {
    readyPreview(.allGranted)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}
