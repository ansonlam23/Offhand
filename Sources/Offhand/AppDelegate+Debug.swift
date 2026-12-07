import AppKit
import OffhandCore

extension AppDelegate {
    func debugMenu() -> NSMenuItem {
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
        debug.addItem(.separator())
        debug.addItem(item("Open Offhand's Chrome", #selector(openChrome)))
        debug.addItem(item("Open Macros Folder", #selector(openMacros)))
        debug.addItem(item("Open Logs Folder", #selector(openLogs)))

        let parent = NSMenuItem(title: "Debug", action: nil, keyEquivalent: "")
        parent.submenu = debug
        return parent
    }

    @objc func dumpTree() {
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
    @objc func pressSevenInCalculator() {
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

    @objc func openChrome() {
        Task {
            do {
                try await Chrome.ensureRunning()
            } catch {
                Notifier.shared.post("Couldn't start Chrome", error.localizedDescription)
            }
        }
    }

    @objc func openMacros() {
        NSWorkspace.shared.open(Paths.macros)
    }

    @objc func openLogs() {
        NSWorkspace.shared.open(Paths.logs)
    }
}
