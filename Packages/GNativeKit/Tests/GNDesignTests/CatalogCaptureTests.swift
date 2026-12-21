import AppKit
@testable import GNDesign
import SwiftUI
import Testing

/// Renders the kit catalog to PNG in both appearances when `GN_CAPTURE_DIR` is set
/// (evidence for SW-30). Skipped otherwise.
@MainActor
@Suite("Catalog capture")
struct CatalogCaptureTests {
    @Test func captureCatalog() throws {
        guard let directory = ProcessInfo.processInfo.environment["GN_CAPTURE_DIR"] else { return }
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        for scheme in [ColorScheme.dark, .light] {
            let data = try render(KitCatalogContent(scheme: scheme), appearance: scheme == .dark ? .darkAqua : .aqua)
            let name = scheme == .dark ? "kit-catalog-dark.png" : "kit-catalog-light.png"
            try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name))
        }
    }

    private func render(_ view: some View, appearance: NSAppearance.Name) throws -> Data {
        _ = NSApplication.shared
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: appearance)
        let size = hosting.fittingSize
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = hosting.appearance
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return try #require(rep.representation(using: .png, properties: [:]))
    }
}
