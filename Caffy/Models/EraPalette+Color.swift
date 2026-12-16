import SwiftUI

/// The palette's colours for views. Kept apart from `EraPalette` so the era
/// pipeline, which builds palettes, doesn't depend on SwiftUI.
extension EraPalette {
    var paper: Color { Color(hex: paperHex) }
    /// Eras saved before the redesign kept the old brown and cream inks;
    /// they show in the current ones.
    var ink: Color { Color(hex: EraPalette.current(inkHex)) }
    var tape: Color { Color(hex: EraPalette.current(tapeHex)).opacity(tapeOpacity) }
}
