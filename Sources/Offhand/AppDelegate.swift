import AppKit
import OffhandCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    let permission = PermissionWatcher()
    let runs = RunManager.shared
    var stopHotKey: HotKey?
    /// Clicking our menu doesn't change the frontmost app, but remember the last
    /// other app anyway so "Dump Tree" never targets Offhand itself.
    var lastApp: NSRunningApplication?
    var copyingProfile = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainMenu.install()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        runs.onChange = { [weak self] in
            self?.updateIcon()
        }
        stopHotKey = HotKey.stopAll { [weak self] in
            Task { @MainActor in
                self?.runs.stopAll()
            }
        }

        trackFrontmostApp()
        Notifier.shared.setUp()

        permission.onGranted = {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                WindowHost.shared.close("permission")
            }
        }
        if !AXPermission.isGranted {
            showPermissionWindow()
        }
    }

    func updateIcon() {
        var symbol = "hand.tap"
        if runs.isAnythingRunning {
            symbol = "hand.tap.fill"
        }
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Offhand")
    }

    private func trackFrontmostApp() {
        let me = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != me {
            lastApp = front
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != me else { return }
            MainActor.assumeIsolated {
                self?.lastApp = app
            }
        }
    }

    @objc func showPermissionWindow() {
        permission.start()
        WindowHost.shared.show("permission", title: "Offhand") {
            PermissionView(watcher: permission)
        }
    }

    func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }
}
