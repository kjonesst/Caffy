import SwiftUI

/// How each listen button looks: its size, shape and colours. The motion is
/// the same on all three.
struct ListenButtonLook {
    enum Kind {
        /// The big pill on a Home card, in the era's colours.
        case pill
        /// The ink bar above an era card's song list.
        case plain
        /// The small ink pill the era card pins over its edge.
        case compact
    }

    let kind: Kind
    let palette: EraPalette

    var height: CGFloat {
        switch kind {
        case .pill: 64
        case .plain: 48
        case .compact: 44
        }
    }

    var isCapsule: Bool { kind != .plain }

    var fill: Color {
        kind == .pill ? palette.ink : Theme.ink
    }

    var text: Color {
        kind == .pill ? palette.paper : Theme.cream
    }

    /// The progress bar, behind the label.
    var progressFill: Color {
        kind == .pill ? palette.solidTape : Theme.softInk
    }

    /// The splash, the traced outline and the update dot.
    var accent: Color { palette.solidTape }

    func font(isProblem: Bool) -> Font {
        switch kind {
        case .pill: Theme.display(isProblem ? 17 : 20, weight: .heavy)
        case .plain: Theme.display(16)
        case .compact: Theme.display(15)
        }
    }

    var iconSize: CGFloat {
        switch kind {
        case .pill: 18
        case .plain: 14
        case .compact: 13
        }
    }

    var arrowSize: CGFloat {
        switch kind {
        case .pill: 17
        case .plain: 14
        case .compact: 13
        }
    }
}

extension EraPalette {
    /// The tape colour without its see-through tape opacity, for strokes and
    /// fills that need to read on a solid button.
    var solidTape: Color { Color(hex: tapeHex) }
}
