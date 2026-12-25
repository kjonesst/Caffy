import SwiftUI
import UIKit

/// An era's name in Fascinate, wrapped over as many lines as it needs.
///
/// Drawn smaller only when one of its words is too wide for a line by itself,
/// such as "Northumberland", which would otherwise break in the middle.
struct WordFittingTitle: View {
    let title: String

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat?

    var body: some View {
        Text(title)
            .font(width.map { Self.font(for: title, width: $0, typeSize: typeSize) } ?? Theme.displayXL)
            .lineHeight(.multiple(factor: 1.0))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            // As wide as there's room for, so the width never depends on the font.
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }

    /// The smallest a title gets, as a share of its usual size: past this, a
    /// broken word is easier to read.
    static let minimumScale: CGFloat = 0.4

    static func font(for title: String, width: CGFloat, typeSize: DynamicTypeSize) -> Font {
        fittingSize(for: title, width: width, typeSize: typeSize).map { .custom(fontName, fixedSize: $0) } ?? Theme.displayXL
    }

    /// The point size at which the widest word of `title` fits in `width`, or
    /// `nil` when it does at the usual size, as nearly every title's does.
    ///
    /// Always whole points: SwiftUI rounds a font's size, and rounding up
    /// would push the last letter onto a line of its own again.
    static func fittingSize(for title: String, width: CGFloat, typeSize: DynamicTypeSize) -> CGFloat? {
        guard width > 1, let base = UIFont(name: fontName, size: Theme.displayXLSize) else { return nil }
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let usual = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: base, compatibleWith: traits)
        // A point to spare, since text is laid out in whole pixels.
        let room = width - 1
        guard widestWord(in: title, font: usual) > room else { return nil }

        let smallest = (usual.pointSize * minimumScale).rounded(.up)
        var size = usual.pointSize.rounded(.down)
        while size > smallest, widestWord(in: title, font: usual.withSize(size)) > room { size -= 1 }
        return size
    }

    /// The width of the widest part of `title` that can't be wrapped.
    private static func widestWord(in title: String, font: UIFont) -> CGFloat {
        // A line can also end after a hyphen, which stays with the word before it.
        title.replacing("-", with: "- ")
            .split(whereSeparator: \.isWhitespace)
            .map { NSAttributedString(string: String($0), attributes: [.font: font]).size().width }
            .max() ?? 0
    }

    private static let fontName = "Fascinate-Regular"
}
