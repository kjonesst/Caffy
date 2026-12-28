import Lottie
import SwiftUI

/// The "caffy" wordmark, animated: five pebbles land along the baseline, each
/// letter blooms up out of its pebble, then every letter hops two or three
/// times at its own pace and comes to rest as the plain wordmark. About 2.5 s
/// at normal speed, on a transparent background.
///
/// The animation is `CaffyBloom.json`, made by `tools/caffy-bloom/generate.py`.
/// It takes up exactly the space of `Text(CaffyWordmark.text)` in Fascinate at
/// `size`, and its resting letters sit exactly on that text's letters, so it can
/// stand in for the wordmark anywhere (the launch screen hands it straight to
/// the real heading). The hops rise above that box: give it some room above.
///
/// With Reduce Motion, the wordmark is shown at rest straight away.
///
///     CaffyBloomWordmark()                            // 56 pt, plays once
///     CaffyBloomWordmark(size: 40, ink: Theme.Night.ink)
///     CaffyBloomWordmark(speed: 1.5, isPlaying: started)
struct CaffyBloomWordmark: View {
    /// The font size, in points, as for `CaffyWordmark.font`.
    var size: CGFloat = CaffyWordmark.fontSize
    /// The letters' colour. The pebbles keep the palette's colours.
    var ink: Color = CaffyWordmark.ink
    /// 1 plays the full 2.5 s; 2 plays it in half the time.
    var speed: Double = 1
    /// false holds the empty first frame (before the pebbles), until it turns true.
    var isPlaying: Bool = true
    var onFinished: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The animation's length at normal speed, in seconds.
    static let duration: Double = 150.0 / 60.0

    /// The markers in `CaffyBloom.json`.
    static let playMarker = "play"
    static let stillMarker = "still"

    /// The comp's geometry, in its own pixels: keep in step with
    /// `tools/caffy-bloom/generate.py` (COMP_W, COMP_H, PEN, BASELINE). The
    /// glyphs there are drawn at 224 px, the wordmark's 56 pt times 4.
    static let compSize = CGSize(width: 678, height: 357)
    static let penInComp = CGPoint(x: 24, y: 280)
    static let compFontSize: CGFloat = 224

    private static let animation = LottieAnimation.named("CaffyBloom")

    /// The markers the animation file has, so tests can check them. Empty if
    /// the file is missing or won't load.
    static var markerNames: [String] { animation?.markerNames ?? [] }
    /// The animation's size in its own pixels, or nil if it won't load.
    static var loadedCompSize: CGSize? { animation.map { $0.size } }

    var body: some View {
        // The hidden text holds the wordmark's place, so layout, baselines and
        // alignment guides behave exactly as for the plain wordmark.
        Text(CaffyWordmark.text)
            .font(Font(CaffyWordmark.loadFont(size: size)))
            .kerning(CaffyWordmark.tracking)
            .fixedSize()
            .hidden()
            .overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                lottie
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Caffy")
    }

    private var scale: CGFloat { size / Self.compFontSize }

    private var lottie: some View {
        LottieView(animation: Self.animation)
            .valueProvider(ColorValueProvider(ink.bloomLottieColor), for: AnimationKeypath(keypath: "**.Letter Fill.Color"))
            // Reduce Motion is handled here, with the still.
            .configuration(LottieConfiguration(reducedMotionOption: .standardMotion))
            .animationSpeed(speed)
            .playbackMode(playbackMode)
            .animationDidFinish { completed in
                if completed { onFinished?() }
            }
            .resizable()
            .frame(width: Self.compSize.width * scale, height: Self.compSize.height * scale)
            // Line the comp's pen and baseline up with the hidden text's.
            .alignmentGuide(.leading) { _ in Self.penInComp.x * scale }
            .alignmentGuide(.firstTextBaseline) { _ in Self.penInComp.y * scale }
            .allowsHitTesting(false)
    }

    private var playbackMode: LottiePlaybackMode {
        if reduceMotion { return .paused(at: .marker(Self.stillMarker)) }
        return isPlaying
            ? .playing(.marker(Self.playMarker, loopMode: .playOnce))
            : .paused(at: .frame(0))
    }
}

private extension Color {
    var bloomLottieColor: LottieColor {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return LottieColor(r: red, g: green, b: blue, a: alpha)
    }
}

// MARK: - Preview

#Preview("On paper") {
    @Previewable @State var run = 0
    let _ = Theme.registerFonts()
    VStack(spacing: 40) {
        CaffyBloomWordmark().id(run)
        // The plain wordmark, to compare the resting letters.
        CaffyTitle()
        Button("Replay") { run += 1 }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Theme.paper)
}

#Preview("At night") {
    let _ = Theme.registerFonts()
    CaffyBloomWordmark(size: 72, ink: Theme.Night.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Night.paper)
}
