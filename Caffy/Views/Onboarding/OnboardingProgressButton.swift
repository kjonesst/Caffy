import SwiftUI

/// The main call to action, which is also the progress bar: a record-red
/// sticker pill that fills with mustard from the left, like the listen button,
/// one step at a time. The fill's front is a wavy ink line with a little sun
/// riding on it, from the landing page's sunset. In dark mode it's a moon.
///
/// One button serves the whole flow, so on each step the sun rolls on from
/// where it was. `OnboardingFillTrack` says where it stops.
struct OnboardingProgressButton: View {
    let action: OnboardingAction
    let step: OnboardingStep

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The label's size, so the sun can stop clear of it. `nil` until it's measured.
    @State private var labelWidth: Double?
    @State private var arrowWidth = 0.0
    /// Counts presses, for the splash and the tap you feel.
    @State private var presses = 0

    private var isNight: Bool { colorScheme == .dark }

    /// The label sits on plain red on Welcome, and on mustard from then on.
    private var isOverFill: Bool { step != .welcome }

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        Button {
            presses += 1
            action.action()
        } label: {
            HStack(spacing: 0) {
                label
                    .foregroundStyle(isOverFill ? Theme.onAccent : palette.buttonLabel)
                    .animation(.easeOut(duration: 0.25), value: isOverFill)
                // Enough for the fill's wavy front, even beside a label that
                // takes all the room there is.
                Spacer(minLength: 14)
                if let systemImage = action.systemImage {
                    // White throughout: on the red, and on the sun, which
                    // comes to rest behind it on the last step. The moon is too
                    // pale for that, so there it turns to ink.
                    Image(systemName: systemImage)
                        .font(.system(.body, weight: .bold))
                        .foregroundStyle(isNight && step.next == nil ? Theme.onAccent : palette.buttonLabel)
                        .animation(.easeOut(duration: 0.2).delay(0.2), value: step)
                        .onGeometryChange(for: Double.self) { $0.size.width } action: { arrowWidth = $0 }
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, OnboardingStyle.buttonPadding)
            .padding(.vertical, 12)
            .frame(minHeight: OnboardingStyle.buttonMinHeight)
            .contentShape(.capsule)
        }
        .buttonStyle(FillButtonStyle(palette: palette) { fill(palette: palette) })
        .overlay { SplashLines(color: palette.title, trigger: presses) }
        // VoiceOver outlines the pill, not the room the splash needs around it.
        .contentShape(.accessibility, .capsule)
        .sensoryFeedback(.impact(weight: .light), trigger: presses)
        .accessibilityValue(Text(OnboardingCopy.Common.progress(step.position, of: OnboardingStep.count)))
        .accessibilityHint(action.hint.map { Text($0) } ?? Text(verbatim: ""))
    }

    private var label: some View {
        let title = String(localized: action.title)
        return SlideText(title: title)
            .multilineTextAlignment(.leading)
            // Measured on a copy: while the label swaps, it's as wide as the
            // wider of the two titles.
            .background(alignment: .leading) {
                Text(title)
                    .onGeometryChange(for: Double.self) { $0.size.width } action: { labelWidth = $0 }
                    .hidden()
            }
            .font(Theme.text(OnboardingStyle.buttonTextSize, weight: .bold, relativeTo: .title3))
            .tracking(-0.2)
            // At the largest text sizes "notifications" is wider than the
            // button. It shrinks to fit two lines rather than break mid-word.
            .lineLimit(2)
            .minimumScaleFactor(0.5)
    }

    private func fill(palette: OnboardingStyle.Palette) -> some View {
        GeometryReader { proxy in
            if let labelWidth {
                let stop = OnboardingFillTrack(
                    width: proxy.size.width,
                    labelEnd: OnboardingStyle.buttonPadding + labelWidth,
                    arrowStart: proxy.size.width - OnboardingStyle.buttonPadding - arrowWidth,
                    arrowWidth: arrowWidth
                ).stop(at: step.position, of: OnboardingStep.count)

                if reduceMotion {
                    SunFill(front: stop.front, sun: stop.sun, showsSun: stop.showsSun, sunColor: palette.buttonFill, isNight: isNight)
                        .id(step)
                        .transition(.opacity)
                } else {
                    SunFill(front: stop.front, sun: stop.sun, showsSun: stop.showsSun, sunColor: palette.buttonFill, isNight: isNight)
                        .animation(OnboardingStyle.fillAnimation, value: stop)
                }
            }
        }
        .animation(reduceMotion ? OnboardingStyle.calmStepAnimation : nil, value: step)
    }
}

/// Where the fill's front and the sun stop on each step.
///
/// The first step is a plain button: the fill and the sun wait out of sight to
/// the left, so an empty bar never shows, and roll in on the next step. The last
/// is full, with the sun behind the arrow. The ones between are evenly spaced
/// over the room between the label and the arrow, so the ink front never runs
/// through either.
nonisolated struct OnboardingFillTrack {
    let width: Double
    /// Where the label ends and the arrow starts, from the button's left edge.
    let labelEnd: Double
    let arrowStart: Double
    let arrowWidth: Double

    nonisolated struct Stop: Equatable {
        /// How far the mustard reaches.
        let front: Double
        /// The sun's centre.
        let sun: Double
        let showsSun: Bool
    }

    /// The sun with its rays.
    static let sunRadius = 19.0
    /// Space kept between the sun and the label, and the sun and the arrow.
    static let clearance = 5.0
    /// Steps closer together than this wouldn't read as moving.
    static let minSpacing = 8.0

    func stop(at position: Int, of count: Int) -> Stop {
        // Before the edge by more than the front's waves and the sun's line.
        if position <= 1 { return Stop(front: -8, sun: -(Self.sunRadius + 4), showsSun: true) }
        // Past the edge by more than the front's waves.
        if position >= count { return Stop(front: width + 8, sun: arrowStart + arrowWidth / 2, showsSun: true) }

        let first = labelEnd + Self.clearance + Self.sunRadius
        let last = arrowStart - Self.clearance - Self.sunRadius
        let gaps = Double(count - 3)
        // The last stop before the end is always the same place, so it only
        // needs the label to clear it. "Turn on notifications" is long enough
        // on a small iPhone to leave no room for the stops before it.
        let fits = last - first >= (position == count - 1 ? 0 : gaps * Self.minSpacing)
        guard gaps > 0, fits else {
            // A very large label leaves no room beside it: the fill runs behind
            // it (ink reads on both colours), and there's no sun to cover it.
            // It still stops short of the arrow, which is white.
            let front = (arrowStart - Self.clearance) * Double(position - 1) / Double(count - 2)
            return Stop(front: front, sun: front, showsSun: false)
        }
        let centre = first + (last - first) * Double(position - 2) / gaps
        return Stop(front: centre, sun: centre, showsSun: true)
    }
}

// MARK: - Drawing

/// The mustard, its wavy ink front, and the sun.
private struct SunFill: View, Animatable {
    var front: Double
    var sun: Double
    let showsSun: Bool
    let sunColor: Color
    /// Draws the sun as a moon: craters, and no rays.
    let isNight: Bool

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(front, sun) }
        set { (front, sun) = (newValue.first, newValue.second) }
    }

    private static let ink = Theme.onAccent
    private static let lineWidth = 2.5
    private static let discRadius = 13.0
    /// Bigger than the sun's disc, as it has no rays to fill the space.
    private static let moonRadius = 15.5
    /// Off centre, so they show it rolling.
    private static let craters: [(x: Double, y: Double, radius: Double)] = [
        (-5, -5, 3.6), (5.5, 1.5, 2.8), (-2.5, 7, 2.2), (4, -8, 1.6),
    ]

    /// Short marker strokes round the sun, long and short in turn.
    private static let rays: Path = {
        var path = Path()
        for ray in 0..<10 {
            let angle = Double(ray) * 2 * .pi / 10
            let end = OnboardingFillTrack.sunRadius - (ray.isMultiple(of: 2) ? 0 : 1.2)
            path.move(to: CGPoint(x: cos(angle) * 16.6, y: sin(angle) * 16.6))
            path.addLine(to: CGPoint(x: cos(angle) * end, y: sin(angle) * end))
        }
        return path
    }()

    var body: some View {
        Canvas { context, size in
            let edge = Self.wave(at: front, height: size.height)
            var mustard = edge
            mustard.addLine(to: CGPoint(x: -10, y: size.height + 10))
            mustard.addLine(to: CGPoint(x: -10, y: -10))
            mustard.closeSubpath()
            context.fill(mustard, with: .color(Theme.sunsetMustard))
            context.stroke(edge, with: .color(Self.ink), style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))

            guard showsSun else { return }
            let radius = isNight ? Self.moonRadius : Self.discRadius
            context.translateBy(x: sun, y: size.height / 2)
            // It rolls: one turn for each circumference it travels.
            context.rotate(by: .radians(sun / OnboardingFillTrack.sunRadius))
            if !isNight {
                context.stroke(Self.rays, with: .color(Self.ink), style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
            }
            context.fill(Self.wobblyCircle(radius: radius), with: .color(isNight ? NightSky.moon : sunColor))
            if isNight {
                for crater in Self.craters {
                    let size = crater.radius * 2
                    let box = CGRect(x: crater.x - crater.radius, y: crater.y - crater.radius, width: size, height: size)
                    context.fill(Path(ellipseIn: box), with: .color(NightSky.crater))
                }
            }
            // The ring is printed a little off the colour, as on the landing page.
            context.translateBy(x: -0.5, y: -0.4)
            context.stroke(Self.wobblyCircle(radius: radius), with: .color(Self.ink), lineWidth: Self.lineWidth)
        }
        .accessibilityHidden(true)
    }

    /// The front, top to bottom. Its waves shift as it moves.
    private static func wave(at x: Double, height: Double) -> Path {
        var path = Path()
        for y in stride(from: -10, through: height + 10, by: 2) {
            let bend = 2.4 * sin(y / 8.5 + x / 14) + 0.8 * sin(y / 4.1 - x / 9)
            let point = CGPoint(x: x + bend, y: y)
            if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    /// Not quite round, like the landing page's sun.
    private static func wobblyCircle(radius: Double) -> Path {
        var path = Path()
        for degrees in stride(from: 0, to: 360, by: 6) {
            let angle = Double(degrees) * .pi / 180
            let reach = radius + 0.25 * sin(3 * angle + 0.6) + 0.15 * sin(5 * angle)
            let point = CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
            if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// A sticker pill, like `StickerButtonStyle`, with a drawing over its fill.
private struct FillButtonStyle<Fill: View>: ButtonStyle {
    let palette: OnboardingStyle.Palette
    @ViewBuilder let fill: Fill

    func makeBody(configuration: Configuration) -> some View {
        let offset = configuration.isPressed ? Theme.stickerOffset : 0
        configuration.label
            .background {
                ZStack {
                    palette.buttonFill
                    fill
                }
                .clipShape(.capsule)
                .overlay { Capsule().strokeBorder(palette.line, lineWidth: Theme.Stroke.bold) }
                .background {
                    Capsule()
                        .fill(palette.buttonShadow)
                        .offset(x: Theme.stickerOffset - offset, y: Theme.stickerOffset - offset)
                        .opacity(configuration.isPressed ? 0 : 1)
                }
            }
            .offset(x: offset, y: offset)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

#Preview("Every step") {
    EveryStepPreview()
}

#Preview("Every step, dark") {
    EveryStepPreview()
        .preferredColorScheme(.dark)
}

private struct EveryStepPreview: View {
    var body: some View {
        VStack(spacing: 16) {
            ForEach(OnboardingStep.allCases, id: \.self) { step in
                let title = switch step {
                case .welcome: OnboardingCopy.Welcome.button
                case .ready: OnboardingCopy.Ready.button
                default: OnboardingCopy.Common.next
                }
                OnboardingProgressButton(action: OnboardingAction(title: title, systemImage: "arrow.right") {}, step: step)
            }
        }
        .padding(24)
        .background { OnboardingBackground() }
    }
}
