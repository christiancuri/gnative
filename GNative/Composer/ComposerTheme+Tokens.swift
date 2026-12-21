import GNDesign
import GNWeb
import SwiftUI

extension ComposerTheme {
    /// The editor colours for `scheme`, from the GNDesign tokens. `surface` is what the editor sits on.
    static func tokens(_ scheme: ColorScheme, surface: GNToken = .bgSurface) -> ComposerTheme {
        ComposerTheme(
            text: GNToken.text.hex(for: scheme), background: surface.hex(for: scheme), muted: GNToken.text3.hex(for: scheme),
            rule: GNToken.border.hex(for: scheme), link: GNToken.accN.hex(for: scheme), isDark: scheme == .dark
        )
    }
}
