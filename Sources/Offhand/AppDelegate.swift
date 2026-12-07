import AppKit
import OffhandCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let permission = PermissionWatcher()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "hand.tap", accessibilityDescription: "Offhand")

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        permission.onGranted = {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                WindowHost.shared.close("permission")
            }
        }
        if !AXPermission.isGranted {
            showPermissionWindow()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !AXPermission.isGranted {
            menu.addItem(item("Grant Accessibility Access…", #selector(showPermissionWindow)))
            menu.addItem(.separator())
        }

        menu.addItem(withTitle: "Quit Offhand", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func showPermissionWindow() {
        permission.start()
        WindowHost.shared.show("permission", title: "Offhand") {
            PermissionView(watcher: permission)
        }
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }
}
