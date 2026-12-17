import SwiftUI

/// Step 3: connect, match, playlists, and a reminder that you listen in
/// Apple Music.
///
/// The page plays in once: the headline fades up, the three cards are dealt
/// in from the left, the + and → appear, then the steps and the footnote
/// drop into place. Continue works the whole time.
///
/// It plays only once, ever. Coming back to the step (Back, or reopening the
/// app mid-onboarding) shows the finished page straight away.
struct HowItWorksStep: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(\.caffySplashActive) private var splashActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(HowItWorksReveal.playedKey) private var entrancePlayed = false
    @State private var reveal: HowItWorksReveal

    init() {
        let played = UserDefaults.standard.bool(forKey: HowItWorksReveal.playedKey)
        _reveal = State(initialValue: played ? .complete : HowItWorksReveal())
    }

    var body: some View {
        OnboardingLayout(
            title: OnboardingCopy.HowItWorks.title,
            message: OnboardingCopy.HowItWorks.message,
            visualMinHeight: 150,
            copyRevealed: reveal.copy,
            primary: OnboardingAction(title: OnboardingCopy.Common.next, systemImage: "arrow.right", action: model.next)
        ) {
            MomentEquationVisual(cardsLanded: reveal.cardsLanded, signsShown: reveal.signs)
        } content: {
            HowItWorksStepList(points: OnboardingCopy.HowItWorks.points, shown: reveal.steps)
            ListenElsewhereNote()
                .droppedIn(reveal.footnote)
                .padding(.top, 6)
        }
        // Waits for the launch splash, so nothing plays hidden under it.
        .task(id: splashActive) { await playEntrance() }
    }

    private func playEntrance() async {
        guard !splashActive, !entrancePlayed, !reveal.isComplete else { return }
        // Marked as played up front, so leaving halfway through doesn't replay it.
        entrancePlayed = true

        if reduceMotion {
            withAnimation(.easeOut(duration: 0.3)) { reveal = .complete }
            return
        }

        // Let the step's own slide-in finish first.
        guard await pause(0.2) else { return }
        reveal.copy = true   // the layout animates this itself

        guard await pause(0.25) else { return }
        for card in 1...3 {
            withAnimation(HowItWorksMotion.throwCard) { reveal.cardsLanded = card }
            guard await pause(0.14) else { return }
        }

        guard await pause(0.28) else { return }
        withAnimation(.easeOut(duration: 0.3)) { reveal.signs = true }

        guard await pause(0.25) else { return }
        for step in 1...3 {
            withAnimation(HowItWorksMotion.drop) { reveal.steps = step }
            guard await pause(0.1) else { return }
        }

        guard await pause(0.05) else { return }
        withAnimation(HowItWorksMotion.drop) { reveal.footnote = true }
    }

    /// Sleeps, and says whether to carry on (false once the step has gone).
    private func pause(_ seconds: Double) async -> Bool {
        do {
            try await Task.sleep(for: .seconds(seconds))
            return true
        } catch {
            return false
        }
    }
}

/// How far the entrance has got.
private struct HowItWorksReveal {
    var copy = false
    var cardsLanded = 0
    var signs = false
    var steps = 0
    var footnote = false

    static let complete = HowItWorksReveal(copy: true, cardsLanded: 3, signs: true, steps: 3, footnote: true)

    /// Set once the entrance has played. Delete it in UserDefaults to see it again.
    static let playedKey = "howItWorksEntrancePlayed"

    var isComplete: Bool { footnote }
}

private enum HowItWorksMotion {
    /// A dealt card: fast, then a small settle as it lands.
    static let throwCard = Animation.spring(response: 0.55, dampingFraction: 0.72)
    /// A step or the footnote dropping into place.
    static let drop = Animation.spring(response: 0.45, dampingFraction: 0.8)
}

private extension View {
    /// Starts off the left edge, spun back, and lands at `restingAngle`.
    func thrown(isLanded: Bool, restingAngle: Double) -> some View {
        modifier(ThrowModifier(isLanded: isLanded, restingAngle: restingAngle))
    }

    /// Starts a little higher and see-through, and drops into place.
    func droppedIn(_ shown: Bool) -> some View {
        modifier(DropModifier(shown: shown))
    }
}

private struct ThrowModifier: ViewModifier {
    let isLanded: Bool
    let restingAngle: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // With Reduce Motion it fades in where it rests.
        let flying = !isLanded && !reduceMotion
        content
            .rotationEffect(.degrees(flying ? restingAngle - 28 : restingAngle))
            .offset(x: flying ? -480 : 0, y: flying ? -24 : 0)
            .opacity(isLanded || !reduceMotion ? 1 : 0)
    }
}

private struct DropModifier: ViewModifier {
    let shown: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : -16)
    }
}

// MARK: - Visual

/// A photo and a song from the same moment add up to a playlist.
/// Decorative: the steps below say the same thing in words.
private struct MomentEquationVisual: View {
    let cardsLanded: Int
    let signsShown: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        // Full size fits a 390 pt screen; smaller phones get the compact row.
        ViewThatFits(in: .horizontal) {
            equation(printWidth: 78, tileWidth: 100, palette: palette)
            equation(printWidth: 62, tileWidth: 84, palette: palette)
        }
        .padding(.horizontal, OnboardingStyle.horizontalPadding)
        // The captions are part of the picture, so they don't grow with text size.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }

    private func equation(printWidth: Double, tileWidth: Double, palette: OnboardingStyle.Palette) -> some View {
        HStack(spacing: 8) {
            MomentPrint(
                appIcon: "ApplePhotosAppIcon",
                seed: "Bondi Beach",
                icon: "photo",
                caption: OnboardingCopy.HowItWorks.photoTime,
                width: printWidth
            )
            .thrown(isLanded: cardsLanded >= 1, restingAngle: -5)

            Image(systemName: "plus")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(palette.title)
                .frame(width: 24, height: 24)
                .background(palette.accent.opacity(0.14), in: .circle)
                .modifier(SignModifier(shown: signsShown))

            MomentPrint(
                appIcon: "AppleMusicAppIcon",
                seed: "Golden Hour",
                icon: "music.note",
                caption: OnboardingCopy.HowItWorks.songTime,
                width: printWidth
            )
            .thrown(isLanded: cardsLanded >= 2, restingAngle: 4)

            Image(systemName: "arrow.right")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.title)
                .modifier(SignModifier(shown: signsShown))

            PlaylistTile(width: tileWidth)
                .thrown(isLanded: cardsLanded >= 3, restingAngle: 0)
        }
    }
}

/// The + and → fade in once the cards have landed.
private struct SignModifier: ViewModifier {
    let shown: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.6)
    }
}

/// A cream print with a square picture and a time stamp under it. The
/// picture is an app's icon when it's in the asset catalog, otherwise a
/// placeholder.
private struct MomentPrint: View {
    let appIcon: String
    let seed: String
    let icon: String
    let caption: LocalizedStringResource
    let width: Double

    var body: some View {
        let inner = width - 12

        VStack(spacing: 6) {
            picture(size: inner)
            Text(caption)
                .font(Theme.mono(9))
                .tracking(0.7)
                .foregroundStyle(Theme.softInk)
                .lineLimit(1)
        }
        .padding(EdgeInsets(top: 6, leading: 6, bottom: 8, trailing: 6))
        .background(Theme.cream, in: .rect(cornerRadius: 10))
        .compositingGroup()
        .shadow(color: Theme.shadow.opacity(0.18), radius: 9, y: 8)
    }

    @ViewBuilder private func picture(size: Double) -> some View {
        if UIImage(named: appIcon) != nil {
            Image(appIcon)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: size * 0.225, style: .continuous))
        } else {
            BurstArtworkView(artwork: .placeholder(seed: seed), iconSymbol: icon, iconSize: size * 0.3)
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: 6))
        }
    }
}

/// The playlist the moment becomes: a four-up cover, its name and two track lines.
private struct PlaylistTile: View {
    let width: Double

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)
        let inner = width - 16

        VStack(alignment: .leading, spacing: 6) {
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                GridRow {
                    cover("Lisbon Tram")
                    cover("Alfama")
                }
                GridRow {
                    cover("Sintra")
                    cover("Belém")
                }
            }
            .frame(width: inner, height: inner * 0.64)

            Text(OnboardingCopy.HowItWorks.playlistName)
                .font(Theme.display(11, weight: .heavy))
                .tracking(-0.1)
                .foregroundStyle(palette.title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Capsule()
                .fill(palette.title.opacity(0.4))
                .frame(width: inner * 0.8, height: 5)
            Capsule()
                .fill(palette.title.opacity(0.2))
                .frame(width: inner * 0.56, height: 5)
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(palette.base)
                .overlay {
                    RoundedRectangle(cornerRadius: 18).fill(palette.accent.opacity(0.14))
                }
                .shadow(color: Theme.shadow.opacity(0.18), radius: 12, y: 10)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18).strokeBorder(palette.faint, lineWidth: 1)
        }
    }

    private func cover(_ seed: String) -> some View {
        BurstArtworkView(artwork: .placeholder(seed: seed))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: 6))
    }
}

// MARK: - Steps

/// The three points as numbered steps, joined by a dashed line. `shown` is
/// how many have dropped in so far.
private struct HowItWorksStepList: View {
    let points: [OnboardingPointContent]
    let shown: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                HowItWorksStepRow(
                    number: index + 1,
                    content: point,
                    isFirst: index == 0,
                    isLast: index == points.count - 1,
                    // The line under this badge draws down once the next step lands.
                    lineDrawn: shown > index + 1
                )
                .droppedIn(shown > index)
            }
        }
    }
}

private struct HowItWorksStepRow: View {
    let number: Int
    let content: OnboardingPointContent
    let isFirst: Bool
    let isLast: Bool
    let lineDrawn: Bool

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var badgeSize = 36.0
    @ScaledMetric(relativeTo: .body) private var textTop = 6.0

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        HStack(alignment: .top, spacing: 14) {
            badge(palette: palette)

            VStack(alignment: .leading, spacing: 3) {
                Text(content.title)
                    .font(Theme.display(OnboardingStyle.pointTitleSize, weight: .bold, relativeTo: .headline))
                    .tracking(-0.2)
                    .foregroundStyle(palette.title)
                Text(content.detail)
                    .font(Theme.display(OnboardingStyle.pointDetailSize, relativeTo: .subheadline))
                    .foregroundStyle(palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, textTop)
            .padding(.bottom, isLast ? 0 : OnboardingStyle.pointSpacing)
        }
        // The line runs from under this badge to the top of the next one.
        .background(alignment: .topLeading) {
            if !isLast {
                DashedLine()
                    .trim(from: 0, to: lineDrawn ? 1 : 0)
                    .stroke(palette.title.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3]))
                    .animation(.easeOut(duration: 0.25), value: lineDrawn)
                    .frame(width: 1.5)
                    .padding(.top, badgeSize + 4)
                    .padding(.bottom, 4)
                    .padding(.leading, badgeSize / 2 - 0.75)
            }
        }
        // VoiceOver reads the title and detail together; the list order gives the number.
        .accessibilityElement(children: .combine)
    }

    private func badge(palette: OnboardingStyle.Palette) -> some View {
        Text(verbatim: String(format: "%02d", number))
            .font(Theme.mono(12, medium: true))
            .foregroundStyle(isFirst ? palette.buttonLabel : palette.title)
            .frame(width: badgeSize, height: badgeSize)
            .background {
                if isFirst {
                    Circle().fill(palette.buttonFill)
                } else {
                    Circle().strokeBorder(palette.title, lineWidth: 1.5)
                }
            }
            .accessibilityHidden(true)
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}

// MARK: - Footnote

/// A soft card reminding you that listening happens in Apple Music.
private struct ListenElsewhereNote: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "arrow.up.forward.app")
                .accessibilityHidden(true)
            Text(OnboardingCopy.HowItWorks.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.display(14, relativeTo: .footnote))
        .foregroundStyle(palette.body)
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card, in: .rect(cornerRadius: OnboardingStyle.statusCardCorner))
        .accessibilityElement(children: .combine)
    }
}

#Preview("Light", traits: .onboarding) {
    OnboardingView(startingAt: .howItWorks)
}

#Preview("Dark", traits: .onboarding) {
    OnboardingView(startingAt: .howItWorks)
        .preferredColorScheme(.dark)
}

#Preview("Largest text", traits: .onboarding) {
    OnboardingView(startingAt: .howItWorks)
        .dynamicTypeSize(.accessibility3)
}
