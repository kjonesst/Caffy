import SwiftUI

/// Every colour, size and timing the onboarding flow uses.
enum OnboardingStyle {
    /// The colours for one appearance. Light mode is Caffy's paper; dark mode
    /// is the night look on the icon's vinyl black.
    struct Palette {
        let title: Color
        let body: Color
        let accent: Color
        let faint: Color
        let buttonFill: Color
        let buttonLabel: Color
        let buttonShadow: Color
        let base: Color
        /// The sticker outline on buttons and cards.
        let line: Color
        /// Status cards on the permission steps.
        let card: Color
        let positive: Color
        let caution: Color
    }

    static func palette(for scheme: ColorScheme) -> Palette {
        scheme == .dark ? night : day
    }

    private static let day = Palette(
        title: Theme.ink,
        body: Theme.inkSoft,
        accent: Theme.redText,
        faint: Theme.ink.opacity(0.12),
        buttonFill: Theme.recordRed,
        buttonLabel: Theme.onRecordRed,
        buttonShadow: Theme.stickerShadow,
        base: Theme.paper,
        line: Theme.line,
        card: Theme.card,
        positive: Theme.tealText,
        caution: Theme.redText
    )

    private static let night = Palette(
        title: Theme.Night.ink,
        body: Theme.Night.inkSoft,
        accent: Theme.sunsetMustard,
        faint: Theme.Night.ink.opacity(0.16),
        buttonFill: Theme.Night.recordRed,
        buttonLabel: Theme.onRecordRed,
        buttonShadow: Theme.Night.shadow,
        base: Theme.Night.paper,
        line: Theme.Night.line,
        card: Theme.Night.card,
        positive: Theme.Night.tealText,
        caution: Theme.Night.redText
    )

    // Spacing.
    static let horizontalPadding = 24.0
    static let copySpacing = 12.0
    static let contentTopSpacing = 16.0
    /// Over a title that leads its page, so it sits where the eye lands.
    static let leadingTitleTopSpace = 56.0
    static let pointSpacing = 18.0
    static let buttonSpacing = 4.0
    static let buttonAreaTopPadding = 12.0
    static let buttonAreaBottomPadding = 8.0
    static let topBarHorizontalPadding = 16.0

    // Sizes.
    static let visualMinHeight = 220.0
    static let heroMinHeight = 280.0
    static let buttonMinHeight = 60.0
    static let secondaryButtonMinHeight = 44.0
    static let topBarButtonSize = 44.0
    static let topBarMaxTypeSize = DynamicTypeSize.xxxLarge
    static let pointIconSize = 40.0
    static let buttonPadding = 24.0
    /// The line under a drawn scene.
    static let sceneLineWidth = Theme.Stroke.bold
    static let sceneBottomSpacing = 20.0

    // Type sizes. Each scales with Dynamic Type through `Theme`.
    static let heroTitleSize = 56.0
    static let heroMessageSize = 22.0
    static let titleSize = 30.0
    static let messageSize = 18.0
    static let pointTitleSize = 17.0
    static let pointDetailSize = 15.0
    static let footnoteSize = 13.0
    static let buttonTextSize = 18.0

    // Motion. Screens slide a little and fade; with Reduce Motion they only fade.
    static let stepAnimation = Animation.easeInOut(duration: 0.35)
    static let calmStepAnimation = Animation.easeInOut(duration: 0.25)
    static let stepSlide = 24.0
    // To or from a step with a scene, the old text fades first, then the blank
    // paper slides, then the new text fades in.
    static let textOutAnimation = Animation.easeOut(duration: 0.18)
    /// A curve, not a spring: a spring that starts while the last one settles
    /// joins it and skips the delay, so the paper would leave before the text.
    static let paperAnimation = Animation.timingCurve(0.3, 0.1, 0.1, 1, duration: 0.7).delay(0.12)
    static let textInDelay = 0.6
    static let textInAnimation = Animation.easeOut(duration: 0.3).delay(textInDelay)
    /// On the last step the paper lands, the burst plays on it, and then the
    /// text comes in. The first is `paperAnimation`'s delay and duration.
    static let paperLandedDelay = 0.82
    static let burstLeadDelay = 0.5
    /// From one scene to the next: the old drawing drops behind the paper, the
    /// sky changes, and the new one comes up. The old one drops with the paper
    /// but further, so no gap opens under it.
    static let sceneSinkAnimation = paperAnimation
    static let skyAnimation = Animation.easeInOut(duration: 0.5).delay(0.2)
    static let sceneRiseDelay = 0.38
    static let sceneRiseAnimation = Animation.smooth(duration: 0.55).delay(sceneRiseDelay)
    /// When the new drawing is all but up, so anything on it can start moving.
    static let sceneRisenDelay = sceneRiseDelay + 0.45
    /// The birds flying on to the next step, a little slower than the paper.
    static let birdsAnimation = Animation.smooth(duration: 1).delay(0.12)
    /// A drawing the paper covers stays put until it's out of sight.
    static let sceneCoveredAnimation = Animation.linear(duration: 0.01).delay(1)
    /// The button's sun rolling to the next step.
    static let fillAnimation = Animation.spring(duration: 0.75, bounce: 0.18)
    /// A card dealt onto the page: fast, then a small settle as it lands.
    static let throwAnimation = Animation.spring(response: 0.55, dampingFraction: 0.72)
    /// How status cards fade in after a permission answer.
    static let statusAnimation = Animation.easeInOut(duration: 0.3)
    /// How long "Apple Music is connected" shows before moving on, when it
    /// was already connected (for example after a reinstall).
    static let autoAdvanceDelay = 1.2

    static let statusCardCorner = 16.0
    static let statusCardPadding = 16.0
}
