//
//  CaffyLaunch.swift
//  Caffy
//
//  The launch animation: the app icon comes to life, the "caffy" wordmark blooms
//  out of five pebbles below it, then flies into the screen's heading. About 3
//  seconds, on paper. The times below follow a 0.3s rest on the sleeve, which
//  covers the system's fade-in.
//
//  0–0.45s     The black record slides out of the teal sleeve.
//  0.45–1.05s  It spins one full turn as the sleeve's dashed circle draws itself on.
//              Meanwhile five pebbles land below, and the Fascinate "caffy" letters
//              bloom up out of them.
//  1.05–1.4s   The record settles while the letters hop, each at its own pace.
//  1.4–2.05s   The last letters hop and come to rest.
//  2.05–2.45s  The paper and the art fade away to reveal the screen underneath,
//              while the wordmark glides and resizes into that screen's heading.
//  2.45–2.75s  The real heading fades in under it, then the splash fades off.
//
//  The sleeve and record are a Lottie animation, `RecordSleeveLaunch.json`, made by
//  `tools/record-sleeve/generate.py`. The wordmark is `CaffyBloomWordmark` (its own
//  Lottie file, played faster here), laid exactly over the SwiftUI text, so it can
//  fly to wherever the heading is. With Reduce Motion, the finished icon and
//  wordmark are shown still, then the splash cross-fades away.
//
//  Usage: `CaffyApp` wraps its root view in `CaffyLaunchContainer`. Home's heading
//  is `CaffyTitle()`; onboarding's Welcome marks its heading with
//  `.caffyTitleTarget()` and uses the entrance helpers below:
//
//      Text(...).caffyTitleTarget()
//      CaffyWordRollText("…")
//      buttons.caffyGlowIn(delay: 0.75)
//
//  Whichever view carries .caffyTitleTarget() is where the title lands — top left,
//  top right, centred, anywhere. It stays hidden during the splash so the title
//  never appears twice. If no screen marks a target, the title simply fades out.
//
//  Font setup: Fascinate ships in `Resources/Fonts` and is registered by
//  `Theme.registerFonts()` (called from `CaffyApp.init`), which must run before
//  `CaffyWordmark.font` is first used.
//

import CoreText
import Lottie
import SwiftUI
import UIKit

// MARK: - Launch container

/// Shows `content` with the Caffy splash on top, and flies the title to the
/// view marked with `.caffyTitleTarget()` before handing over.
struct CaffyLaunchContainer<Content: View>: View {
    private let content: Content
    /// Hides the real heading while the splash's wordmark stands in for it.
    @State private var splashActive = true
    @State private var showSplash = true
    @State private var titleTarget: CGRect?

    /// How long the real heading takes to fade in under the splash's wordmark.
    private static var headingFadeIn: Double { 0.15 }

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ZStack {
            content
                .environment(\.caffySplashActive, splashActive)
                .environment(\.caffyReportTitleFrame, { frame in titleTarget = frame })

            if showSplash {
                CaffyRecordLaunch(target: titleTarget) {
                    // The real heading fades in under the wordmark that has just
                    // landed on it, then the splash's wordmark fades off it (which
                    // also blends the ink into onboarding's cream night title).
                    // Fading both at once would leave the title half see-through.
                    withAnimation(.easeOut(duration: Self.headingFadeIn)) { splashActive = false }
                    Task {
                        try? await Task.sleep(for: .seconds(Self.headingFadeIn))
                        withAnimation(.easeOut(duration: Self.headingFadeIn)) { showSplash = false }
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

// MARK: - Title target

private struct CaffySplashActiveKey: EnvironmentKey {
    static let defaultValue = false
}

private struct CaffyReportTitleFrameKey: EnvironmentKey {
    static let defaultValue: (CGRect) -> Void = { _ in }
}

extension EnvironmentValues {
    var caffySplashActive: Bool {
        get { self[CaffySplashActiveKey.self] }
        set { self[CaffySplashActiveKey.self] = newValue }
    }
    var caffyReportTitleFrame: (CGRect) -> Void {
        get { self[CaffyReportTitleFrameKey.self] }
        set { self[CaffyReportTitleFrameKey.self] = newValue }
    }
}

extension View {
    /// Marks this view as the place the splash title flies to. Put it directly on
    /// the heading Text (before any .frame or .padding) so its frame is the text itself.
    func caffyTitleTarget() -> some View {
        modifier(CaffyTitleTargetModifier())
    }
}

private struct CaffyTitleTargetModifier: ViewModifier {
    @Environment(\.caffySplashActive) private var splashActive
    @Environment(\.caffyReportTitleFrame) private var report

    func body(content: Content) -> some View {
        content
            .opacity(splashActive ? 0 : 1)
            .background {
                // Only while the splash needs it. On Home the heading scrolls,
                // so reporting afterwards would update the launch container
                // (which wraps the whole app) on every scroll frame.
                if splashActive {
                    GeometryReader { geometry in
                        let frame = geometry.frame(in: .global)
                        Color.clear.task(id: frame) { report(frame) }
                    }
                }
            }
    }
}

// MARK: - Wordmark

/// The Caffy wordmark: Fascinate, 56pt, no extra spacing, in ink.
enum CaffyWordmark {
    static let text = "caffy"
    static let fontSize: CGFloat = 56
    static let tracking: CGFloat = 0
    static let ink = Theme.ink   // #1C1C1C, the icon's vinyl black
    static let font: CTFont = loadFont(size: fontSize)

    /// Finds Fascinate in the app bundle (registered by `Theme.registerFonts()`).
    /// Falls back to the heavy system font if it is missing.
    static func loadFont(size: CGFloat) -> CTFont {
        let name = "Fascinate-Regular"
        let font = CTFontCreateWithName(name as CFString, size, nil)
        if (CTFontCopyPostScriptName(font) as String) == name { return font }
        #if DEBUG
        print("⚠️ Fascinate not found in the app bundle — using the system font.")
        #endif
        return UIFont.systemFont(ofSize: size, weight: .heavy) as CTFont
    }
}

/// The Caffy wordmark as a regular SwiftUI view, built from the exact same font,
/// size, spacing and colour as the splash, already marked as the title target.
struct CaffyTitle: View {
    var body: some View {
        Text(CaffyWordmark.text)
            .font(Font(CaffyWordmark.font))
            .kerning(CaffyWordmark.tracking)
            .foregroundStyle(CaffyWordmark.ink)
            .caffyTitleTarget()
    }
}

// MARK: - Onboarding entrance helpers

/// Text that rolls in word by word once the splash has handed over
/// (or straight away if there's no splash on screen). Style it like normal Text:
///
///     CaffyWordRollText("Turn your photos and places into playlists.")
///         .font(.title3)
///         .foregroundStyle(.secondary)
struct CaffyWordRollText: View {
    let text: String
    var alignment: HorizontalAlignment = .center
    var startDelay: Double = 0.05     // after the splash hands over
    var wordDelay: Double = 0.07      // between words

    @Environment(\.caffySplashActive) private var splashActive
    @State private var shown = false

    init(_ text: String, alignment: HorizontalAlignment = .center,
         startDelay: Double = 0.05, wordDelay: Double = 0.07) {
        self.text = text
        self.alignment = alignment
        self.startDelay = startDelay
        self.wordDelay = wordDelay
    }

    var body: some View {
        let words = text.split(separator: " ").map(String.init)
        CaffyFlowLayout(alignment: alignment, spacing: 5, lineSpacing: 4) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                Text(word)
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown ? 0 : 14)
                    .blur(radius: shown ? 0 : 3)
                    .animation(.spring(response: 0.45, dampingFraction: 0.82)
                                .delay(startDelay + Double(index) * wordDelay),
                               value: shown)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .task(id: splashActive) {
            if !splashActive { shown = true }
        }
    }

    /// How long the whole line takes to roll in — handy for timing what comes after it.
    var totalDuration: Double {
        startDelay + Double(max(text.split(separator: " ").count - 1, 0)) * wordDelay + 0.45
    }
}

/// Wraps words onto lines, like a paragraph, so each word can animate on its own.
struct CaffyFlowLayout: Layout {
    var alignment: HorizontalAlignment = .center
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = makeRows(maxWidth: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in makeRows(maxWidth: bounds.width, subviews: subviews) {
            var x: CGFloat
            switch alignment {
            case .leading:  x = bounds.minX
            case .trailing: x = bounds.maxX - row.width
            default:        x = bounds.minX + (bounds.width - row.width) / 2
            }
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func makeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

extension View {
    /// Fades the view in, then gives it a warm glow that blooms and settles, once the
    /// splash has handed over (or straight away if there's no splash on screen).
    /// Use `delay` to wait for the text above to finish rolling in, and `glowDelay`
    /// for how long after the fade starts the glow begins.
    func caffyGlowIn(delay: Double = 0.6,
                     glowDelay: Double = 0.5,
                     color: Color = .caffyGlow) -> some View {
        modifier(CaffyGlowInModifier(delay: delay, glowDelay: glowDelay, color: color))
    }
}

extension Color {
    /// The warm halo `caffyGlowIn` leaves around a view.
    static let caffyGlow = Color(red: 0.86, green: 0.60, blue: 0.36)
}

private struct CaffyGlowInModifier: ViewModifier {
    let delay: Double
    let glowDelay: Double
    let color: Color

    @Environment(\.caffySplashActive) private var splashActive
    @State private var shown = false      // 1. faded in, no glow yet
    @State private var glowing = false    // 2. glow blooms
    @State private var settled = false    // 3. glow settles to a soft halo

    private var glowOpacity: Double {
        guard glowing else { return 0 }
        return settled ? 0.28 : 0.8
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : 0.94)
            .brightness(glowing && !settled ? 0.08 : 0)
            .shadow(color: color.opacity(glowOpacity), radius: glowing && !settled ? 24 : 10)
            .task(id: splashActive) {
                guard !splashActive, !shown else { return }
                try? await Task.sleep(for: .seconds(delay))
                withAnimation(.easeOut(duration: 0.45)) { shown = true }
                try? await Task.sleep(for: .seconds(glowDelay))
                withAnimation(.easeOut(duration: 0.4)) { glowing = true }
                try? await Task.sleep(for: .seconds(0.4))
                withAnimation(.easeInOut(duration: 0.7)) { settled = true }
            }
    }
}

// MARK: - Splash view

/// The record slides out of its sleeve and spins while the wordmark blooms in
/// below, then the wordmark glides to `target` as the paper and art fade away.
struct CaffyRecordLaunch: View {
    /// Where the title should end up, in global (screen) coordinates. nil = fade out.
    var target: CGRect? = nil
    var onFinished: (() -> Void)? = nil

    // Timing, in seconds. The Lottie file is 1.4 s long (84 frames at 60 fps).
    /// The sleeve rests this long first, so the slide isn't lost in the system's
    /// fade from the launch screen.
    static let leadIn = 0.3
    static let wordmarkAt = 0.45          // the pebbles land as the record starts spinning
    static let recordEndsAt = 1.4         // the record's Lottie file's last frame
    /// The wordmark's bloom, sped up from its full length to about 1.6 s.
    static let bloomLength = 1.6
    static let bloomSpeed = CaffyBloomWordmark.duration / bloomLength
    /// Once the record has settled and the letters have come to rest.
    static let handOffAt = max(recordEndsAt, wordmarkAt + bloomLength)
    static let handOffDuration = 0.4      // fade away, title glides into place
    static let reducedMotionHold = 1.0    // how long the still shows with Reduce Motion

    /// The markers in `RecordSleeveLaunch.json`.
    static let playMarker = "play"
    static let stillMarker = "still"

    private static let animation = LottieAnimation.named("RecordSleeveLaunch")

    /// The markers the animation file has, so tests can check them. Empty if the
    /// file is missing or won't load.
    static var markerNames: [String] { animation?.markerNames ?? [] }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playing = false
    @State private var wordmarkShown = false
    @State private var handingOff = false
    /// The splash wordmark's own frame, in global coordinates, to fly from.
    @State private var wordmarkFrame: CGRect = .zero

    var body: some View {
        GeometryReader { geometry in
            let artSize = min(geometry.size.width * 0.8, 360)
            ZStack {
                Theme.paper
                    .opacity(handingOff ? 0 : 1)

                VStack(spacing: 4) {
                    LottieView(animation: Self.animation)
                        // Reduce Motion is handled here, with the still.
                        .configuration(LottieConfiguration(reducedMotionOption: .standardMotion))
                        .playbackMode(playbackMode)
                        .resizable()
                        .frame(width: artSize, height: artSize)
                        .opacity(handingOff ? 0 : 1)
                    wordmark
                }
                // A little above centre, like the title it hands over to.
                .offset(y: -geometry.size.height * 0.04)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())                         // blocks taps during the splash
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Caffy")
        .task { await run() }
    }

    private var playbackMode: LottiePlaybackMode {
        if reduceMotion { return .paused(at: .marker(Self.stillMarker)) }
        return playing
            ? .playing(.marker(Self.playMarker, loopMode: .playOnce))
            : .paused(at: .frame(0))
    }

    // MARK: Wordmark

    private var wordmark: some View {
        // A hidden copy holds the wordmark's place and measures it. The one you
        // see is drawn over it: measuring that one would include its own hops and
        // glide, and every step of the glide would then move its own target.
        wordmarkText
            .hidden()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { wordmarkFrame = $0 }
            .overlay {
                CaffyBloomWordmark(speed: Self.bloomSpeed, isPlaying: wordmarkShown)
                    // Glide into the heading: line the top-left corners up, and match its height.
                    .scaleEffect(glide.scale, anchor: .topLeading)
                    .offset(glide.offset)
                    .opacity(fadesOut ? 0 : 1)
            }
    }

    private var wordmarkText: some View {
        Text(CaffyWordmark.text)
            .font(Font(CaffyWordmark.font))
            .kerning(CaffyWordmark.tracking)
            .foregroundStyle(CaffyWordmark.ink)
            .fixedSize()
    }

    /// With nowhere to go (or with Reduce Motion), the wordmark fades instead of flying.
    private var flies: Bool {
        guard let target, target.height > 0, wordmarkFrame.height > 0 else { return false }
        return !reduceMotion
    }

    /// Without a flight, the wordmark fades away with the paper, and the real
    /// heading fades in after.
    private var fadesOut: Bool { handingOff && !flies }

    private var glide: (scale: CGFloat, offset: CGSize) {
        guard handingOff, flies, let target else { return (1, .zero) }
        return (target.height / wordmarkFrame.height,
                CGSize(width: target.minX - wordmarkFrame.minX, height: target.minY - wordmarkFrame.minY))
    }

    // MARK: Timing

    private func run() async {
        if reduceMotion {
            // The finished icon and wordmark, still; then they fade away with
            // the paper, and the real heading fades in.
            wordmarkShown = true
            guard await sleep(Self.reducedMotionHold) else { return }
            withAnimation(.easeInOut(duration: Self.handOffDuration)) { handingOff = true }
            guard await sleep(Self.handOffDuration) else { return }
            onFinished?()
            return
        }

        guard await sleep(Self.leadIn) else { return }
        playing = true

        guard await sleep(Self.wordmarkAt) else { return }
        wordmarkShown = true

        guard await sleep(Self.handOffAt - Self.wordmarkAt) else { return }
        withAnimation(.easeInOut(duration: Self.handOffDuration)) { handingOff = true }

        // A frame or two extra, so the wordmark has fully landed.
        guard await sleep(Self.handOffDuration + 0.05) else { return }
        onFinished?()
    }

    /// False if the splash went away while waiting.
    private func sleep(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }
}

// MARK: - Preview

// Previews don't run `CaffyApp.init`, so each one loads the bundled fonts first.

#Preview("Splash → Home") {
    let _ = Theme.registerFonts()
    CaffyLaunchContainer {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Spacer()
                    CaffyTitle()          // top right, as an example target
                }
                Text("Home").font(.title2.bold())
                Spacer()
            }
            .padding()
        }
    }
}

#Preview("Splash → Onboarding") {
    let _ = Theme.registerFonts()
    CaffyLaunchContainer {
        VStack(spacing: 20) {
            Spacer()
            CaffyTitle()
            CaffyWordRollText("Your photos and places, turned into playlists that grow with you.")
                .font(.title3)
                .foregroundStyle(Theme.inkSoft)
                .padding(.horizontal, 32)
            Spacer()
            Button {
            } label: {
                Text("Get Started")
                    .font(.headline)
                    .foregroundStyle(Theme.onRecordRed)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.recordRed, in: Capsule())
            }
            .padding(.horizontal, 32)
            .caffyGlowIn(delay: 0.75)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.paper)
    }
}

#Preview("Splash only") {
    let _ = Theme.registerFonts()
    CaffyRecordLaunch()
}
