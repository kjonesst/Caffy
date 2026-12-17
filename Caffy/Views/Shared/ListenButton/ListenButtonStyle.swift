import SwiftUI

/// How each listen button looks: its size, shape and colours. The motion is
/// the same on all three.
struct ListenButtonLook {
    enum Kind {
        /// The big pill on a Home card.
        case pill
        /// The bar above an era card's song list.
        case plain
        /// The small pill the era card pins over its edge.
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

    /// Listen is the main thing to do, so every listen button is a record-red
    /// sticker with white text, the same on every era.
    var fill: Color { Theme.recordRed }

    /// White on the red, except while the mustard progress shows behind the
    /// label (`overProgress`: loading, and "Playlist ready"), when white
    /// wouldn't read: then ink, which reads on the red still showing too.
    func text(overProgress: Bool) -> Color {
        overProgress ? Theme.onAccent : Theme.onRecordRed
    }

    /// The pill's icon circle: white in every state, on the red and on the
    /// mustard progress alike.
    var iconCircle: Color { Theme.onRecordRed }

    /// The progress bar, behind the label, under ink text.
    var progressFill: Color { Theme.sunsetMustard }

    /// The splash, the traced outline and the update dot: marker ink.
    var accent: Color { Theme.ink }

    /// The sticker outline.
    var stroke: CGFloat { kind == .compact ? Theme.Stroke.thin : Theme.Stroke.bold }

    func font(isProblem: Bool) -> Font {
        switch kind {
        case .pill: Theme.text(isProblem ? 17 : 19, weight: .bold)
        case .plain: Theme.text(16, weight: .bold)
        case .compact: Theme.text(15, weight: .bold)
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
