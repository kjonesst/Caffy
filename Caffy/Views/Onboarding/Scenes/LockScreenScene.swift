import SwiftUI

/// Sizes and places for the lock screen, in points on a 402 pt wide iPhone.
/// Everything is placed from the middle of the top edge.
private enum LockScreenStyle {
    static let designWidth = 402.0
    /// Down to just under the "One a day" sticker. Taller stages show more of
    /// the phone; shorter ones shrink the whole picture.
    static let designHeight = 345.0
    static let maxScale = 1.2

    static let phone = CGSize(width: 248, height: 620)
    static let phoneCorner = 46.0
    static let bezel = 11.0
    static let phoneX = -29.0
    static let phoneTop = 8.0

    static let recordSize = 247.0
    static let recordX = 100.0
    static let recordTop = 56.0

    static let bannerWidth = 355.0
    static let bannerTop = 176.0
    static let bannerTilt = -2.0
    static let iconSize = 44.0

    static let limitX = 99.0
    static let limitTop = 302.0
    static let limitTilt = 3.0

    static func font(_ size: Double, _ weight: Theme.Weight) -> Font {
        .custom(weight.rawValue, fixedSize: size)
    }
}

/// A lock screen for the Notifications step, standing behind the paper against
/// the Photos step's sky. Once it has come up, a record slides out from behind
/// it and one of Caffy's notifications lands on top. It's a picture, so its
/// text stays the same size at every text size.
struct LockScreenScene: View {
    var arrival = OnboardingScene.Arrival.opening

    @State private var recordOut = false
    @State private var bannerLanded = false
    @State private var limitShown = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.caffySplashActive) private var splashActive

    private typealias Copy = OnboardingCopy.Notifications
    private typealias Style = LockScreenStyle

    private static let title = NotificationCopy.newTripTitle(title: "", place: String(localized: Copy.examplePlace))
    private static let message = NotificationCopy.newTripBody(songs: 23, days: 4)

    /// What VoiceOver reads. The stage is hidden from it, so the step says this.
    static var label: LocalizedStringResource { Copy.visualLabel(title: title, body: message) }

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        // Not clipped: the paper hides the rest of the phone.
        GeometryReader { proxy in
            let scale = min(proxy.size.height / Style.designHeight, proxy.size.width / Style.designWidth, Style.maxScale)
            picture(palette: palette)
                .frame(width: proxy.size.width / max(scale, 0.01), height: proxy.size.height / max(scale, 0.01), alignment: .top)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .accessibilityHidden(true)
        // Waits for the launch splash, so nothing plays hidden under it.
        .task(id: splashActive) { await playEntrance() }
    }

    private func picture(palette: OnboardingStyle.Palette) -> some View {
        ZStack(alignment: .top) {
            VinylRecord(label: palette.buttonFill, line: palette.line)
                .frame(width: Style.recordSize, height: Style.recordSize)
                .rotationEffect(.degrees(recordOut || reduceMotion ? 0 : -120))
                .offset(x: recordOut || reduceMotion ? Style.recordX : Style.phoneX, y: Style.recordTop)
                .opacity(recordOut || !reduceMotion ? 1 : 0)

            LockScreenPhone()
                .sticker(Theme.onAccent, radius: Style.phoneCorner, line: palette.line, shadow: palette.buttonShadow)
                .offset(x: Style.phoneX, y: Style.phoneTop)

            banner(palette: palette)
                .rotationEffect(.degrees(Style.bannerTilt))
                .scaleEffect(bannerLanded || reduceMotion ? 1 : 0.9)
                .offset(y: Style.bannerTop - (bannerLanded || reduceMotion ? 0 : 90))
                .opacity(bannerLanded ? 1 : 0)

            limit(palette: palette)
                .rotationEffect(.degrees(Style.limitTilt))
                .scaleEffect(limitShown || reduceMotion ? 1 : 0.6)
                .offset(x: Style.limitX, y: Style.limitTop)
                .opacity(limitShown ? 1 : 0)
        }
    }

    private func banner(palette: OnboardingStyle.Palette) -> some View {
        HStack(spacing: 12) {
            Image("CaffyAppIcon")
                .resizable()
                .frame(width: Style.iconSize, height: Style.iconSize)
                .clipShape(.rect(cornerRadius: Style.iconSize * 0.225, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Self.title)
                    .font(Style.font(16, .bold))
                    .foregroundStyle(palette.title)
                Text(verbatim: Self.message)
                    .font(Style.font(14, .regular))
                    .foregroundStyle(palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 17)
        .padding(.horizontal, 18)
        .frame(width: Style.bannerWidth)
        .sticker(palette.card, line: palette.line, shadow: palette.buttonShadow)
    }

    private func limit(palette: OnboardingStyle.Palette) -> some View {
        Text(Copy.limit)
            .font(Style.font(15, .bold))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 15)
            .padding(.vertical, 7)
            // The day sky is mustard too, so there it's white.
            .background(colorScheme == .dark ? Theme.sunsetMustard : Theme.card, in: .capsule)
            .overlay { Capsule().strokeBorder(palette.line, lineWidth: Theme.Stroke.thin) }
    }

    private func playEntrance() async {
        guard !splashActive, !limitShown else { return }
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.3)) {
                recordOut = true
                bannerLanded = true
                limitShown = true
            }
            return
        }
        do {
            // The phone comes up from behind the paper first.
            try await Task.sleep(for: .seconds(arrival == .swapped ? OnboardingStyle.sceneRisenDelay : 0.3))
            withAnimation(.smooth(duration: 0.7)) { recordOut = true }
            try await Task.sleep(for: .seconds(0.35))
            withAnimation(OnboardingStyle.throwAnimation) { bannerLanded = true }
            try await Task.sleep(for: .seconds(0.35))
            withAnimation(OnboardingStyle.throwAnimation) { limitShown = true }
        } catch {
            // Left the step partway through.
        }
    }
}

/// The phone's face: a sunset wallpaper, the date and the time.
private struct LockScreenPhone: View {
    private typealias Copy = OnboardingCopy.Notifications
    private typealias Style = LockScreenStyle

    var body: some View {
        let screen = CGSize(width: Style.phone.width - Style.bezel * 2, height: Style.phone.height - Style.bezel * 2)

        ZStack(alignment: .top) {
            Theme.onAccent
            // Wider than the screen, with the sunset's glow under the notification.
            StarterPhoto.sunset
                .resizable()
                .frame(width: 384, height: 480)
                .offset(x: 33)
            // Darkens the sky, so the time reads.
            LinearGradient(
                stops: [
                    .init(color: Theme.onAccent.opacity(0.4), location: 0.55),
                    .init(color: Theme.onAccent.opacity(0), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: 230)
            Capsule()
                .fill(Theme.onAccent)
                .frame(width: 74, height: 21)
                .padding(.top, 10)
            VStack(spacing: -4) {
                Text(Copy.lockScreenDate)
                    .font(Style.font(14, .semibold))
                Text(Copy.lockScreenTime)
                    .font(Style.font(64, .bold))
                    .tracking(-1)
            }
            .foregroundStyle(Theme.card)
            .padding(.top, 44)
        }
        .frame(width: screen.width, height: screen.height, alignment: .top)
        .clipShape(.rect(cornerRadius: Style.phoneCorner - Style.bezel, style: .continuous))
        .padding(Style.bezel)
    }
}

/// The record from the app icon: black, with broken cream grooves.
private struct VinylRecord: View {
    let label: Color
    let line: Color

    /// Each groove's distance from the middle and the parts of it that show.
    private static let grooves: [(radius: Double, dash: [CGFloat])] = [
        (103, [120, 34]), (86, [70, 52]), (69, [96, 26]),
    ]

    var body: some View {
        ZStack {
            Circle().fill(Theme.onAccent)
            Circle().strokeBorder(line, lineWidth: Theme.Stroke.bold)
            ForEach(Self.grooves, id: \.radius) { groove in
                Circle()
                    .stroke(Theme.paper.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: groove.dash))
                    .frame(width: groove.radius * 2, height: groove.radius * 2)
            }
            Circle()
                .fill(label)
                .frame(width: 84, height: 84)
            Circle()
                .fill(Theme.paper)
                .frame(width: 12, height: 12)
        }
    }
}
