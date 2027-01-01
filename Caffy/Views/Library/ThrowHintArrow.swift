import SwiftUI

/// The little marker arrow under an era sheet's playlist, which draws itself
/// in while the list is pulled past its bottom: keep pushing up, and the
/// card is thrown away. It undraws when the pull ends.
///
/// The shaft goes first, then the head, in one go like a pen would. With
/// Reduce Motion it fades instead.
struct ThrowHintArrow: View {
    let isDrawn: Bool
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 22, height: 34)

    var body: some View {
        UpArrow()
            .trim(from: 0, to: isDrawn || reduceMotion ? 1 : 0)
            .stroke(color, style: StrokeStyle(lineWidth: Theme.Stroke.bold, lineCap: .round, lineJoin: .round))
            .frame(width: Self.size.width, height: Self.size.height)
            .opacity(isDrawn || !reduceMotion ? 1 : 0)
            // Drawn at a pen's pace, and out of the way quickly.
            .animation(isDrawn ? .easeInOut(duration: 0.45) : .easeIn(duration: 0.18), value: isDrawn)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// An arrow pointing up, a little bowed and uneven so it looks drawn by hand.
/// Its strokes are in the order a pen makes them, for `trim`.
private struct UpArrow: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        return Path { path in
            // The shaft, from the bottom up.
            path.move(to: point(0.42, 1))
            path.addCurve(to: point(0.52, 0), control1: point(0.66, 0.7), control2: point(0.36, 0.34))
            // The head, over the tip from left to right.
            path.move(to: point(0, 0.36))
            path.addQuadCurve(to: point(0.52, 0), control: point(0.34, 0.2))
            path.addQuadCurve(to: point(1, 0.32), control: point(0.7, 0.18))
        }
    }
}

#Preview {
    @Previewable @State var isDrawn = false
    VStack(spacing: 40) {
        ThrowHintArrow(isDrawn: isDrawn, color: Theme.ink)
        Button("Draw") { isDrawn.toggle() }
    }
    .padding(60)
    .background(Theme.paper)
}
