import SwiftUI

/// For the last step when something is still off: someone shrugs, with a print
/// over each hand, one for photos and one for music. Whichever is off is still
/// an empty print. The checklist below says the same in words.
struct MissingPrintsScene: View {
    let hasPhotos: Bool
    let hasMusic: Bool

    var body: some View {
        SceneStage { size, clock in
            let height = min(size.height * 0.66, 308)
            // The hands' places on the drawing.
            let center = size.width / 2
            let print = height * 0.38
            let y = size.floor - height * 0.37 - print * 0.78

            ScenePersonView(
                person: .shrugging, height: height, x: center, stage: size, clock: clock, beat: 0.9, energy: 0.5
            )
            DrawnPrint(drawing: hasPhotos ? "PrintSunset" : nil, symbol: "photo", tape: Theme.sleeveTeal, side: print)
                .rotationEffect(.degrees(-6))
                .position(x: center - height * 0.4, y: y)
            DrawnPrint(drawing: hasMusic ? "PrintGig" : nil, symbol: "music.note", tape: Theme.card, side: print)
                .rotationEffect(.degrees(5))
                .position(x: center + height * 0.43, y: y)
        }
    }
}

/// One of the landing page's taped prints: a small drawing in a cream border,
/// or a dashed space where one will go.
private struct DrawnPrint: View {
    let drawing: String?
    let symbol: String
    let tape: Color
    let side: Double

    var body: some View {
        Group {
            if let drawing {
                Image(drawing).resizable()
            } else {
                Rectangle()
                    .strokeBorder(Theme.inkSoft, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 6]))
                    .overlay {
                        Image(systemName: symbol)
                            .font(.system(size: side * 0.28, weight: .semibold))
                            .foregroundStyle(Theme.inkSoft)
                    }
            }
        }
        .padding(side * 0.07)
        .frame(width: side, height: side)
        .background(Theme.card)
        .overlay { Rectangle().strokeBorder(Theme.line, lineWidth: Theme.Stroke.thin) }
        .overlay(alignment: .top) {
            tape.opacity(0.9)
                .frame(width: side * 0.44, height: side * 0.16)
                .rotationEffect(.degrees(-4))
                .offset(y: -side * 0.09)
        }
    }
}
