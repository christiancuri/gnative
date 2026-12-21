import AppKit
import GNCore
import WebKit

/// Gmail's single keys (`c r a f e # j k s u /`) and `g` chords. They work in the list and in the reader, never while a text field is being
/// edited, never in the composer, a sheet or Settings, and only with the Gmail set chosen.
@MainActor
final class SingleKeyMonitor {
    private let center: MenuCommandCenter
    private let set: () -> ShortcutSet
    private let composerOpen: () -> Bool
    private var monitor: Any?
    private var chordStart: (stroke: KeyStroke, at: Date)?
    private static let chordWindow: TimeInterval = 1.2

    init(center: MenuCommandCenter, set: @escaping () -> ShortcutSet, composerOpen: @escaping () -> Bool) {
        self.center = center
        self.set = set
        self.composerOpen = composerOpen
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let handled = MainActor.assumeIsolated { self.handle(event) }
            return handled ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard set() == .gmail, event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.shift, .capsLock, .numericPad, .function])
        guard flags.isEmpty, let typed = event.characters, typed.count == 1, !composerOpen(), isFocusSuitable(event.window) else { return false }
        let stroke = KeyStroke(typed)
        if let start = chordStart, Date().timeIntervalSince(start.at) <= Self.chordWindow {
            chordStart = nil
            guard let command = ShortcutTable.command(for: start.stroke, then: typed, in: .gmail) else { return false }
            return center.perform(.shortcut(command))
        }
        chordStart = nil
        if ShortcutTable.chordPrefixes(in: .gmail).contains(stroke) {
            chordStart = (stroke, Date())
            return true
        }
        guard let command = ShortcutTable.command(for: stroke, in: .gmail) else { return false }
        return center.perform(.shortcut(command))
    }

    private func isFocusSuitable(_ window: NSWindow?) -> Bool {
        guard let window, window.attachedSheet == nil else { return false }
        let identifier = window.identifier?.rawValue ?? ""
        if ["settings", "composer", "onboarding"].contains(where: identifier.localizedCaseInsensitiveContains) { return false }
        if window is NSPanel { return false }
        let responder = window.firstResponder
        if let text = responder as? NSTextView, text.isEditable || text.isFieldEditor { return false }
        return !(responder is NSTextField)
    }
}
