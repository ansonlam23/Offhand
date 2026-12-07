import AppKit
import OffhandCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let permission = PermissionWatcher()
    /// Clicking our menu doesn't change the frontmost app, but remember the last
    /// other app anyway so "Dump Tree" never targets Offhand itself.
    private var lastApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "hand.tap", accessibilityDescription: "Offhand")

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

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

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !AXPermission.isGranted {
            menu.addItem(item("Grant Accessibility Access…", #selector(showPermissionWindow)))
            menu.addItem(.separator())
        }

        menu.addItem(debugMenu())
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Offhand", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func debugMenu() -> NSMenuItem {
        let debug = NSMenu()
        var dumpTitle = "Dump Accessibility Tree"
        if let name = lastApp?.localizedName {
            dumpTitle = "Dump Accessibility Tree of “\(name)”"
        }
        let dump = item(dumpTitle, #selector(dumpTree))
        dump.isEnabled = lastApp != nil && AXPermission.isGranted
        debug.addItem(dump)
        let press = item("Test: Press 7 in Calculator", #selector(pressSevenInCalculator))
        press.isEnabled = AXPermission.isGranted
        debug.addItem(press)
        debug.addItem(item("Open Offhand's Chrome", #selector(openChrome)))
        debug.addItem(item("Open Logs Folder", #selector(openLogs)))

        let parent = NSMenuItem(title: "Debug", action: nil, keyEquivalent: "")
        parent.submenu = debug
        return parent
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

    @objc private func dumpTree() {
        guard let app = lastApp else { return }
        let name = app.localizedName ?? "app"
        Task.detached {
            let started = Date()
            let snapshot = RunningApps.snapshot(of: app)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let text = snapshot.text + "\n\n(\(snapshot.lines.count) elements listed, read in \(ms) ms)\n"
            let safeName = name.replacingOccurrences(of: "/", with: "-")
            let url = Paths.logs.appendingPathComponent("tree-\(safeName).txt")
            try? text.write(to: url, atomically: true, encoding: .utf8)
            await MainActor.run {
                _ = NSWorkspace.shared.open(url)
            }
        }
    }

    /// The stage-two smoke test: press a button in a background app without touching the cursor.
    @objc private func pressSevenInCalculator() {
        guard let calculator = RunningApps.find("com.apple.calculator") else {
            Notifier.shared.post("Calculator isn't running", "Open Calculator, leave it in the background, and try again.")
            return
        }
        Task.detached {
            let app = AXElement.application(calculator.processIdentifier)
            var message = ""
            if let seven = AXLocate.find(Locator(role: "AXButton", title: "7"), in: app) {
                do {
                    let action = try AXActions.press(seven)
                    message = "Pressed \(seven.summary) with \(action)."
                } catch {
                    message = error.localizedDescription
                }
            } else if ScreenLock.isLocked {
                message = ScreenLock.explanation
            } else {
                message = "Couldn't find the 7 button. Is Calculator in Basic mode?"
            }
            await Notifier.shared.post("Calculator test", message)
        }
    }

    @objc private func openChrome() {
        Task {
            do {
                try await Chrome.ensureRunning()
            } catch {
                Notifier.shared.post("Couldn't start Chrome", error.localizedDescription)
            }
        }
    }

    @objc private func openLogs() {
        NSWorkspace.shared.open(Paths.logs)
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
