import SwiftUI

/// Wraps preview and catalog content on `bg-surface` in a given appearance.
public struct GNSurfaceHost<Content: View>: View {
    private let scheme: ColorScheme
    private let background: GNToken
    private let content: Content

    public init(_ scheme: ColorScheme, background: GNToken = .bgSurface, @ViewBuilder content: () -> Content) {
        self.scheme = scheme
        self.background = background
        self.content = content()
    }

    public var body: some View {
        content
            .padding(GNSpacing.xl)
            .background(background.color)
            .environment(\.colorScheme, scheme)
            .preferredColorScheme(scheme)
    }
}

extension AccountTint {
    /// Fictional sample colours for previews and the catalog.
    static let sampleTomato = AccountPalette.entries[0].tint
    static let sampleBlue = AccountPalette.entries[9].tint
    static let sampleCitron = AccountPalette.entries[3].tint
    static let sampleGreen = AccountPalette.entries[5].tint
    static let sampleViolet = AccountPalette.entries[11].tint
    static let samplePink = AccountPalette.entries[13].tint
}
