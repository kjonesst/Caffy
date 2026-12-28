import SwiftUI

/// The shape every onboarding step shares: a visual on top, then the title,
/// message and any extra content. A step can also lead with its title, with
/// the visual under it.
///
/// The buttons are handed up to `OnboardingView`, which pins one set of them
/// at the bottom for the whole flow (see `OnboardingActions`).
///
/// When the text is too big to fit (large Dynamic Type sizes), the page
/// scrolls under the buttons instead of clipping.
struct OnboardingLayout<Visual: View, Content: View>: View {
    enum Prominence {
        /// Big title and message, for the Welcome screen.
        case hero
        case regular
    }

    enum VisualStyle {
        /// Sits on the paper, under the top bar.
        case inset
        /// Sits on the paper between the title and the message, so the title is
        /// the first thing read.
        case belowTitle
        /// Leaves room for a drawn scene, up behind the top bar and the status
        /// bar. `OnboardingStage` draws it there, so `visual` isn't used.
        case scene
        /// The same between the title and the message: the title stands on the
        /// scene's sky, and the paper starts under the drawing.
        case sceneBelowTitle

        var leadsWithTitle: Bool { self == .belowTitle || self == .sceneBelowTitle }
    }

    let title: LocalizedStringResource
    let message: LocalizedStringResource?
    let prominence: Prominence
    let visualStyle: VisualStyle
    /// Under the top bar; a scene also covers the space behind it.
    let visualMinHeight: Double
    /// False hides the title and message, so a step can fade them in itself.
    let copyRevealed: Bool
    /// What VoiceOver reads for a scene that shows something worth hearing.
    /// The drawing itself is hidden from it.
    let sceneLabel: LocalizedStringResource?
    let primary: OnboardingAction
    let secondary: OnboardingAction?
    let visual: Visual
    let content: Content

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.onboardingStep) private var step

    init(
        title: LocalizedStringResource,
        message: LocalizedStringResource? = nil,
        prominence: Prominence = .regular,
        visualStyle: VisualStyle = .inset,
        visualMinHeight: Double = OnboardingStyle.visualMinHeight,
        copyRevealed: Bool = true,
        sceneLabel: LocalizedStringResource? = nil,
        primary: OnboardingAction,
        secondary: OnboardingAction? = nil,
        @ViewBuilder visual: () -> Visual,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.message = message
        self.prominence = prominence
        self.visualStyle = visualStyle
        self.visualMinHeight = visualMinHeight
        self.copyRevealed = copyRevealed
        self.sceneLabel = sceneLabel
        self.primary = primary
        self.secondary = secondary
        self.visual = visual()
        self.content = content()
    }

    private var palette: OnboardingStyle.Palette { OnboardingStyle.palette(for: colorScheme) }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if visualStyle.leadsWithTitle {
                        // Up to this much air over the title; less on a small screen.
                        Color.clear.frame(minHeight: OnboardingStyle.copySpacing, maxHeight: OnboardingStyle.leadingTitleTopSpace)
                        titleText
                            .background { titleSky }
                            .revealed(copyRevealed)
                            .padding(.horizontal, OnboardingStyle.horizontalPadding)
                    }

                    framedVisual(insets: proxy.safeAreaInsets)

                    copy
                        .padding(.horizontal, OnboardingStyle.horizontalPadding)
                        .padding(.bottom, OnboardingStyle.copySpacing)

                    if !OnboardingButtonBar.isPinned(at: dynamicTypeSize) {
                        OnboardingButtonBar(actions: actions)
                    }
                }
                // Fills the screen when it fits, so the visual takes the
                // spare room; grows past it and scrolls when it doesn't.
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Text fades out under the buttons. The automatic style is a flat
            // band, which hides the paper's texture.
            .scrollEdgeEffectStyle(.soft, for: .bottom)
        }
        .preference(key: OnboardingActionsKey.self, value: [actions])
    }

    private var actions: OnboardingActions {
        OnboardingActions(step: step, primary: primary, secondary: secondary)
    }

    @ViewBuilder private func framedVisual(insets: EdgeInsets) -> some View {
        switch visualStyle {
        case .inset, .belowTitle:
            visual
                .frame(maxWidth: .infinity, minHeight: visualMinHeight, maxHeight: .infinity)
        case .scene:
            sceneSpace(minHeight: visualMinHeight + insets.top)
                .padding(.top, -insets.top)
                .padding(.bottom, OnboardingStyle.sceneBottomSpacing)
        case .sceneBelowTitle:
            sceneSpace(minHeight: visualMinHeight)
                .padding(.top, OnboardingStyle.contentTopSpacing)
                .padding(.bottom, OnboardingStyle.sceneBottomSpacing)
        }
    }

    /// Clear sky behind a title that stands on it, so no star touches a letter.
    @ViewBuilder private var titleSky: some View {
        if visualStyle == .sceneBelowTitle, colorScheme == .dark {
            OnboardingScene.lockScreen.sky(in: SceneColors.colors(for: colorScheme))
                .padding(-10)
                .blur(radius: 5)
        }
    }

    /// Room for the drawing, which `OnboardingStage` puts here.
    @ViewBuilder private func sceneSpace(minHeight: Double) -> some View {
        let space = Color.clear
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity)
            .anchorPreference(key: OnboardingSceneSpaceKey.self, value: .bounds) {
                [OnboardingSceneSpace(step: step, bounds: $0)]
            }
        if let sceneLabel {
            space
                .accessibilityElement()
                .accessibilityLabel(Text(sceneLabel))
                .accessibilityAddTraits(.isImage)
        } else {
            space
        }
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: OnboardingStyle.copySpacing) {
            if !visualStyle.leadsWithTitle {
                titleText
                    .revealed(copyRevealed)
            }

            if let message {
                messageText(message)
                    .revealed(copyRevealed, delay: 0.08)
            }

            content
                .padding(.top, OnboardingStyle.contentTopSpacing - OnboardingStyle.copySpacing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// On the Welcome hero, the launch splash's title glides into this heading.
    @ViewBuilder private var titleText: some View {
        let text = Text(title)
            .font(titleFont)
            .tracking(prominence == .hero ? CaffyWordmark.tracking : -0.3)
            .foregroundStyle(palette.title)
        if prominence == .hero {
            text
                .caffyTitleTarget()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        } else {
            text
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// On the Welcome hero, the message rolls in word by word once the splash hands over.
    @ViewBuilder private func messageText(_ message: LocalizedStringResource) -> some View {
        if prominence == .hero {
            CaffyWordRollText(String(localized: message), alignment: .leading)
                .font(messageFont)
                .foregroundStyle(palette.title)
        } else {
            Text(message)
                .font(messageFont)
                .foregroundStyle(palette.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var titleFont: Font {
        prominence == .hero
            // The hero is the wordmark, in Fascinate like the launch title. Other
            // titles are sentences, so they use Shantell Sans Bold.
            ? Theme.display(OnboardingStyle.heroTitleSize, relativeTo: .largeTitle)
            : Theme.text(OnboardingStyle.titleSize, weight: .bold, relativeTo: .largeTitle)
    }

    private var messageFont: Font {
        prominence == .hero
            ? Theme.text(OnboardingStyle.heroMessageSize, weight: .medium, relativeTo: .title2)
            : Theme.text(OnboardingStyle.messageSize, relativeTo: .body)
    }

}

extension OnboardingLayout where Content == EmptyView {
    init(
        title: LocalizedStringResource,
        message: LocalizedStringResource? = nil,
        prominence: Prominence = .regular,
        visualStyle: VisualStyle = .inset,
        visualMinHeight: Double = OnboardingStyle.visualMinHeight,
        copyRevealed: Bool = true,
        primary: OnboardingAction,
        secondary: OnboardingAction? = nil,
        @ViewBuilder visual: () -> Visual
    ) {
        self.init(
            title: title,
            message: message,
            prominence: prominence,
            visualStyle: visualStyle,
            visualMinHeight: visualMinHeight,
            copyRevealed: copyRevealed,
            primary: primary,
            secondary: secondary,
            visual: visual,
            content: { EmptyView() }
        )
    }
}

/// A step that opens with a drawn scene. `sceneMinHeight` has no default, so a
/// step with a visual of its own can't end up here by leaving it out.
extension OnboardingLayout where Visual == EmptyView {
    init(
        title: LocalizedStringResource,
        message: LocalizedStringResource? = nil,
        sceneMinHeight: Double,
        leadsWithTitle: Bool = false,
        sceneLabel: LocalizedStringResource? = nil,
        primary: OnboardingAction,
        secondary: OnboardingAction? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: title,
            message: message,
            visualStyle: leadsWithTitle ? .sceneBelowTitle : .scene,
            visualMinHeight: sceneMinHeight,
            sceneLabel: sceneLabel,
            primary: primary,
            secondary: secondary,
            visual: { EmptyView() },
            content: content
        )
    }
}

extension View {
    /// Fades and lifts the view into place when `shown` turns true.
    func revealed(_ shown: Bool, delay: Double = 0) -> some View {
        modifier(RevealModifier(shown: shown, delay: delay))
    }
}

private struct RevealModifier: ViewModifier {
    let shown: Bool
    let delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            // With Reduce Motion it only fades.
            .offset(y: shown || reduceMotion ? 0 : 8)
            .animation(.easeOut(duration: reduceMotion ? 0.3 : 0.4).delay(reduceMotion ? 0 : delay), value: shown)
    }
}

extension View {
    /// A card dealt onto the page: starts off `edge`, spun back, and lands at
    /// `restingAngle`. Animate `isLanded` with `OnboardingStyle.throwAnimation`.
    func thrown(isLanded: Bool, restingAngle: Double, from edge: HorizontalEdge = .leading) -> some View {
        modifier(ThrowModifier(isLanded: isLanded, restingAngle: restingAngle, edge: edge))
    }
}

private struct ThrowModifier: ViewModifier {
    let isLanded: Bool
    let restingAngle: Double
    let edge: HorizontalEdge

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // With Reduce Motion it fades in where it rests.
        let flying = !isLanded && !reduceMotion
        let side = edge == .leading ? -1.0 : 1
        content
            .rotationEffect(.degrees(flying ? restingAngle + side * 28 : restingAngle))
            .offset(x: flying ? side * 480 : 0, y: flying ? -24 : 0)
            .opacity(isLanded || !reduceMotion ? 1 : 0)
    }
}

// MARK: - Content pieces

/// One point in a list, with its symbol in a soft circle.
struct OnboardingPoint: View {
    let content: OnboardingPointContent

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var iconSize = OnboardingStyle.pointIconSize

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        HStack(alignment: .top, spacing: 14) {
            Image(systemName: content.symbol)
                .font(.system(size: iconSize * 0.45, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(width: iconSize, height: iconSize)
                .background(palette.accent.opacity(0.14), in: .circle)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(content.title)
                    .font(Theme.text(OnboardingStyle.pointTitleSize, weight: .semibold, relativeTo: .headline))
                    .foregroundStyle(palette.title)
                Text(content.detail)
                    .font(Theme.text(OnboardingStyle.pointDetailSize, relativeTo: .subheadline))
                    .foregroundStyle(palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        // VoiceOver reads the title and detail together.
        .accessibilityElement(children: .combine)
    }
}

/// A list of points with even spacing.
struct OnboardingPointList: View {
    let points: [OnboardingPointContent]

    var body: some View {
        VStack(alignment: .leading, spacing: OnboardingStyle.pointSpacing) {
            ForEach(points) { OnboardingPoint(content: $0) }
        }
    }
}

/// The tone of a status card or badge.
enum OnboardingTone {
    case positive
    case neutral
    case caution

    func color(in palette: OnboardingStyle.Palette) -> Color {
        switch self {
        case .positive: palette.positive
        case .neutral: palette.accent
        case .caution: palette.caution
        }
    }
}

/// What a permission step shows once the user has answered.
struct OnboardingStatus {
    let tone: OnboardingTone
    let symbol: String
    let title: LocalizedStringResource
    let detail: LocalizedStringResource
}

/// A short note about a permission answer: what works, what doesn't, and
/// what to do about it.
struct OnboardingStatusCard: View {
    let status: OnboardingStatus

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        HStack(alignment: .top, spacing: 12) {
            Image(systemName: status.symbol)
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(status.tone.color(in: palette))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(status.title)
                    .font(Theme.text(OnboardingStyle.pointTitleSize, weight: .semibold, relativeTo: .headline))
                    .foregroundStyle(palette.title)
                Text(status.detail)
                    .font(Theme.text(OnboardingStyle.pointDetailSize, relativeTo: .subheadline))
                    .foregroundStyle(palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(OnboardingStyle.statusCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sticker(palette.card, radius: OnboardingStyle.statusCardCorner, line: palette.line, shadow: palette.buttonShadow)
        .accessibilityElement(children: .combine)
    }
}

/// Paper by day; black card stock, with its own fibres and specks, by night.
struct OnboardingBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if colorScheme == .dark {
            NightPaperBackground()
        } else {
            PaperBackground()
        }
    }
}
