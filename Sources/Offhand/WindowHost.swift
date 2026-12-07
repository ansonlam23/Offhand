import AppKit
import SwiftUI

/// Keeps one window per key and brings it forward instead of opening duplicates.
@MainActor
final class WindowHost: NSObject, NSWindowDelegate {
    static let shared = WindowHost()
    private var windows: [String: NSWindow] = [:]

    func show<Content: View>(_ key: String, title: String, @ViewBuilder content: () -> Content) {
        if let existing = windows[key] {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(contentViewController: NSHostingController(rootView: content()))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        windows[key] = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close(_ key: String) {
        windows[key]?.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== window }
    }
}
