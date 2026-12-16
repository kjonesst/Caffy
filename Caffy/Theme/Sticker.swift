import SwiftUI

/// The icon's cut-out sticker look: a fill, a thick marker outline and a hard
/// offset shadow with no blur.
struct StickerBackground: ViewModifier {
    var fill: Color
    var radius: CGFloat = Theme.Radius.lg
    var stroke: CGFloat = Theme.Stroke.bold
    var line: Color = Theme.line
    var shadow: Color = Theme.stickerShadow
    /// Pressed stickers drop their shadow and sit down onto the paper.
    var pressed = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let offset = pressed ? 0 : Theme.stickerOffset
        content
            .background {
                shape
                    .fill(fill)
                    .overlay { shape.strokeBorder(line, lineWidth: stroke) }
                    .background {
                        shape
                            .fill(shadow)
                            .offset(x: offset, y: offset)
                            .opacity(pressed ? 0 : 1)
                    }
            }
    }
}

extension View {
    /// Puts the view on a sticker: `fill`, a `line` outline and a hard shadow.
    func sticker(
        _ fill: Color = Theme.card,
        radius: CGFloat = Theme.Radius.lg,
        stroke: CGFloat = Theme.Stroke.bold,
        line: Color = Theme.line,
        shadow: Color = Theme.stickerShadow,
        pressed: Bool = false
    ) -> some View {
        modifier(StickerBackground(fill: fill, radius: radius, stroke: stroke, line: line, shadow: shadow, pressed: pressed))
    }

    /// A hard offset shadow with no blur, for shapes that draw their own
    /// outline (photos, prints).
    func stickerShadow(_ color: Color = Theme.stickerShadow, offset: CGFloat = Theme.stickerOffset) -> some View {
        shadow(color: color, radius: 0, x: offset, y: offset)
    }
}

/// Buttons as stickers. Primary is record red (one per screen); secondary is
/// sleeve teal. Labels are always ink, never white. A pressed button drops its
/// shadow and sits down onto the paper.
struct StickerButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
        case plain
    }

    var fill: Color = Theme.recordRed
    var line: Color = Theme.line
    var shadow: Color = Theme.stickerShadow
    /// `nil` draws a capsule.
    var radius: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .sticker(
                            fill,
                            radius: radius ?? proxy.size.height / 2,
                            line: line,
                            shadow: shadow,
                            pressed: configuration.isPressed
                        )
                }
            }
            .offset(x: configuration.isPressed ? Theme.stickerOffset : 0, y: configuration.isPressed ? Theme.stickerOffset : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension StickerButtonStyle.Kind {
    var fill: Color {
        switch self {
        case .primary: Theme.recordRed
        case .secondary: Theme.sleeveTeal
        case .plain: Theme.card
        }
    }
}

extension ButtonStyle where Self == StickerButtonStyle {
    /// A sticker button. Style the label (font, padding, ink colour) yourself.
    static func sticker(_ kind: StickerButtonStyle.Kind = .primary, radius: CGFloat? = nil) -> StickerButtonStyle {
        StickerButtonStyle(fill: kind.fill, radius: radius)
    }

    static func sticker(fill: Color, line: Color = Theme.line, shadow: Color = Theme.stickerShadow, radius: CGFloat? = nil) -> StickerButtonStyle {
        StickerButtonStyle(fill: fill, line: line, shadow: shadow, radius: radius)
    }
}
