import SwiftUI

/// The round sticker button in the top corner of every screen. Opens the
/// profile (`ProfileSheet`), which in DEBUG builds also holds the
/// developer tools.
///
/// It's a big target: a 56pt circle (growing a little with the text size)
/// that also takes taps just outside its edge. A press throws a ring of ink
/// lines, like the listen button's splash.
struct ProfileButton: View {
    @Environment(ProfilePresenter.self) private var profile
    /// Counts presses, for the splash and the tap.
    @State private var presses = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var scaledSide: CGFloat = 56
    @ScaledMetric(relativeTo: .body) private var scaledIcon: CGFloat = 22

    /// Capped so the largest text sizes don't crowd the screen titles.
    private var side: CGFloat { min(scaledSide, 68) }
    private var iconSize: CGFloat { min(scaledIcon, 27) }

    /// How long the splash plays on its own before the sheet rises over it.
    /// Building the sheet briefly holds up the splash, so most of the burst
    /// plays first.
    private static let sheetDelay = Duration.milliseconds(320)

    var body: some View {
        @Bindable var profile = profile
        Button {
            presses += 1
            openProfile()
        } label: {
            Image(systemName: "person.fill")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: side, height: side)
        }
        .buttonStyle(ProfileButtonStyle())
        // On the button itself, so VoiceOver's outline is the button and
        // not the splash's wider canvas.
        .accessibilityLabel("Profile")
        .overlay {
            RoundSplashLines(color: Theme.ink, radius: side / 2, trigger: presses)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: presses)
        .sheet(isPresented: $profile.isOpen) {
            ProfileSheet()
        }
    }

    private func openProfile() {
        guard !reduceMotion else {
            profile.isOpen = true
            return
        }
        Task {
            try? await Task.sleep(for: Self.sheetDelay)
            profile.isOpen = true
        }
    }
}

/// The teal sticker circle (the app's own sticker button), with a tap area
/// that reaches past its edge.
private struct ProfileButtonStyle: ButtonStyle {
    /// How far past the circle taps still count.
    static let hitMargin: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        StickerButtonStyle(fill: Theme.sleeveTeal)
            .makeBody(configuration: configuration)
            .padding(Self.hitMargin)
            // Square, so a tap near the circle's diagonal still counts.
            .contentShape(.rect)
    }
}

#Preview("Profile button") {
    @Previewable @State var presses = 0
    VStack(spacing: 40) {
        ProfileButton()
        // Replays the splash on its own, without opening the sheet.
        Button("Replay splash") { presses += 1 }
        Circle()
            .fill(Theme.sleeveTeal)
            .frame(width: 56, height: 56)
            .overlay { RoundSplashLines(color: Theme.ink, radius: 28, trigger: presses) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Theme.paper)
    .environment(ProfilePresenter())
}
