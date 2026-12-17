import SwiftUI

/// What a listen button says and which state it's in.
/// `EraListenButton.display(for:…)` works it out.
struct ListenDisplay: Equatable {
    enum Phase: Equatable {
        /// No playlist yet.
        case ready
        /// The playlist exists.
        case visit
        /// The user added songs to the playlist in Apple Music that the
        /// button hasn't announced yet.
        case update(count: Int)
        /// Checking an existing playlist, and it's taking a moment.
        case checking
        /// Making or updating the playlist.
        case loading(EraPublisher.PublishProgress)
        /// Just made or updated: "Playlist ready".
        case finished
        /// Something stopped it; the title says what.
        case problem
    }

    var phase: Phase
    var title: String

    /// Publishing is under way: shows a spinner and ignores taps.
    var isWorking: Bool {
        switch phase {
        case .checking, .loading, .finished: true
        case .ready, .visit, .update, .problem: false
        }
    }

    /// Something stopped it; a tap tries again (or opens Settings).
    var isProblem: Bool { phase == .problem }

    static let ready = ListenDisplay(phase: .ready, title: String(localized: "Listen in Apple Music"))
    static let visit = ListenDisplay(phase: .visit, title: String(localized: "Visit my playlist"))
    static let finished = ListenDisplay(phase: .finished, title: String(localized: "Playlist ready"))

    static func update(count: Int) -> ListenDisplay {
        let title = count == 1
            ? String(localized: "1 new song in your playlist")
            : String(localized: "\(count) new songs in your playlist")
        return ListenDisplay(phase: .update(count: count), title: title)
    }

    static func loading(_ progress: EraPublisher.PublishProgress) -> ListenDisplay {
        ListenDisplay(phase: .loading(progress), title: progress.step.title(isUpdate: progress.isUpdate))
    }

    static func problem(_ title: String) -> ListenDisplay {
        ListenDisplay(phase: .problem, title: title)
    }
}

/// One-off effects the button plays when its owner asks: a splash as it's
/// pressed, and the arrow's dash as Apple Music opens.
struct ListenEffects: Equatable {
    var press = 0
    var arrow = 0
}

/// The listen button, in any of its looks: a background that fills with
/// progress, an icon, the label, and the ↗, with the 3D button's motion
/// (splash, traced outline, arrow dash, letter swap). Everything moves left
/// → right, like Apple Music opening.
///
/// It only draws; `EraListenButton` decides what it says and does.
struct ListenStateButton: View {
    let look: ListenButtonLook
    let display: ListenDisplay
    var effects = ListenEffects()
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Counts entries into `.finished`, for the outline's lap.
    @State private var finishLaps = 0
    /// Counts entries into `.problem`, for the nudge.
    @State private var problemNudges = 0

    private var shape: AnyShape {
        look.isCapsule ? AnyShape(Capsule()) : AnyShape(Rectangle())
    }

    private var isUpdate: Bool {
        if case .update = display.phase { true } else { false }
    }

    var body: some View {
        Button(action: action) {
            content
                .foregroundStyle(look.text)
                .frame(maxWidth: .infinity, minHeight: look.height)
                .background { background }
                .overlay {
                    OutlineTrace(isCapsule: look.isCapsule, color: look.accent, loops: isUpdate, lapTrigger: finishLaps)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(display.isWorking)
        .overlay {
            SplashLines(color: look.accent, trigger: effects.press)
        }
        .keyframeAnimator(initialValue: 0.0, trigger: problemNudges) { button, x in
            button.offset(x: x)
        } keyframes: { _ in
            if reduceMotion {
                MoveKeyframe(0.0)
            } else {
                CubicKeyframe(8.0, duration: 0.1)
                CubicKeyframe(-3.0, duration: 0.12)
                CubicKeyframe(0.0, duration: 0.13)
            }
        }
        .onChange(of: display.phase) { old, new in
            if new == .finished { finishLaps += 1 }
            if new == .problem, old != .problem { problemNudges += 1 }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: effects.press)
        .sensoryFeedback(trigger: display.phase) { old, new in
            switch (old, new) {
            case (.loading(let before), .loading(let after)) where before.step != after.step: .selection
            case (_, .finished): .success
            case (let old, .problem) where old != .problem: .error
            default: nil
            }
        }
        .accessibilityLabel(display.title)
        .accessibilityValue(accessibilityProgress)
        .accessibilityHint(display.isProblem ? "Tries again" : "Opens this era's playlist in Apple Music, making it first if needed")
    }

    private var accessibilityProgress: String {
        guard case .loading(let progress) = display.phase else { return "" }
        return (progress.step.startFraction).formatted(.percent.precision(.fractionLength(0)))
    }

    // MARK: - Layers

    private var background: some View {
        ZStack {
            Rectangle().fill(look.fill)
            ListenProgressFill(phase: display.phase, color: look.progressFill)
        }
        .clipShape(shape)
        .overlay {
            // The pill keeps its printed look: a thin highlight on top.
            if look.kind == .pill {
                shape.stroke(.white.opacity(0.35), lineWidth: 1).mask(alignment: .top) {
                    Rectangle().frame(height: 2)
                }
            }
        }
        .shadow(color: Color(hex: 0x281206).opacity(shadowOpacity), radius: shadowRadius, y: shadowRadius * 0.8)
    }

    private var shadowOpacity: Double {
        switch look.kind {
        case .pill: 0.34
        case .compact: 0.28
        case .plain: 0
        }
    }

    private var shadowRadius: CGFloat {
        look.kind == .pill ? 11 : 8
    }

    @ViewBuilder
    private var content: some View {
        switch look.kind {
        case .pill:
            HStack(spacing: 14) {
                icon
                    .foregroundStyle(look.fill)
                    .frame(width: 48, height: 48)
                    .background(look.text, in: .circle)
                labelWithDot
                    .frame(maxWidth: .infinity, alignment: .leading)
                arrow
            }
            .padding(.leading, 8)
            .padding(.trailing, 22)
            .padding(.vertical, 8)
        case .plain:
            labelWithDot
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 40)
                .overlay(alignment: .leading) { icon.frame(width: 20) }
                .overlay(alignment: .trailing) { arrow }
                .padding(.horizontal, 14)
        case .compact:
            HStack(spacing: 8) {
                icon.frame(width: 16)
                labelWithDot
                arrow
            }
            .padding(.horizontal, 16)
        }
    }

    private var labelWithDot: some View {
        HStack(spacing: 8) {
            if isUpdate {
                UpdateDot(color: look.accent)
                    .transition(.scale.combined(with: .opacity))
            }
            SlideText(title: display.title)
                .font(look.font(isProblem: display.isProblem))
                .tracking(look.kind == .pill ? -0.2 : 0)
                .lineLimit(look.kind == .plain ? 2 : 1)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(look.kind == .plain ? .center : .leading)
        }
        .animation(.easeOut(duration: 0.2), value: isUpdate)
    }

    @ViewBuilder
    private var icon: some View {
        Group {
            switch display.phase {
            case .checking, .loading:
                ProgressView()
                    .controlSize(look.kind == .pill ? .regular : .small)
                    .tint(look.kind == .pill ? look.fill : look.text)
            default:
                Image(systemName: iconName)
                    .font(.system(size: look.iconSize, weight: display.isProblem || look.kind != .pill ? .bold : .regular))
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .transition(.opacity)
        .animation(.easeOut(duration: 0.2), value: display.phase)
    }

    private var iconName: String {
        switch display.phase {
        case .ready: "play.fill"
        case .visit, .update: "music.note.list"
        case .finished: "checkmark"
        case .problem: "exclamationmark"
        case .checking, .loading: "play.fill"
        }
    }

    private var arrow: some View {
        ArrowDash(
            systemName: display.isProblem ? "arrow.clockwise" : "arrow.up.right",
            size: look.arrowSize,
            trigger: effects.arrow
        )
        .opacity(isBusy ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: isBusy)
    }

    /// Checking or loading: the spinner shows, and the arrow hides until
    /// there's something to open.
    private var isBusy: Bool {
        switch display.phase {
        case .checking, .loading: true
        default: false
        }
    }
}
