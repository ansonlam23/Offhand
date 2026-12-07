import AppKit
import OffhandCore

extension AppDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !AXPermission.isGranted {
            menu.addItem(item("Grant Accessibility Access…", #selector(showPermissionWindow)))
            menu.addItem(.separator())
        }

        menu.addItem(item("New Macro…", #selector(newMacro), key: "n"))
        menu.addItem(.separator())

        let saved = MacroStore.all()
        if saved.isEmpty {
            let empty = NSMenuItem(title: "No macros yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for macro in saved {
            menu.addItem(macroItem(macro))
        }

        menu.addItem(.separator())
        let stop = item("Stop All Macros", #selector(stopAll), key: ".")
        stop.keyEquivalentModifierMask = [.control, .option, .command]
        stop.isEnabled = runs.isAnythingRunning
        menu.addItem(stop)

        menu.addItem(.separator())
        menu.addItem(chromeMenu())
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(debugMenu())
        menu.addItem(withTitle: "Quit Offhand", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func macroItem(_ saved: SavedMacro) -> NSMenuItem {
        let key = saved.url.path
        let running = runs.isRunning(key)
        let entry = NSMenuItem(title: saved.name, action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        if let problem = saved.problem {
            entry.title = "⚠︎ " + saved.name
            let note = NSMenuItem(title: problem, action: nil, keyEquivalent: "")
            note.isEnabled = false
            submenu.addItem(note)
        } else {
            if running {
                entry.state = .on
            }
            let run = item("Run", #selector(runMacro(_:)))
            run.representedObject = saved.url
            run.isEnabled = !running
            submenu.addItem(run)
            let stop = item("Stop", #selector(stopMacro(_:)))
            stop.representedObject = saved.url
            stop.isEnabled = running
            submenu.addItem(stop)
            if let target = saved.macro?.target {
                let on = NSMenuItem(title: "Target: \(target.summary)", action: nil, keyEquivalent: "")
                on.isEnabled = false
                submenu.addItem(on)
            }
        }

        submenu.addItem(.separator())
        let edit = item("Edit JSON…", #selector(editMacro(_:)))
        edit.representedObject = saved.url
        submenu.addItem(edit)
        let reveal = item("Show in Finder", #selector(revealMacro(_:)))
        reveal.representedObject = saved.url
        submenu.addItem(reveal)
        let trash = item("Move to Trash", #selector(trashMacro(_:)))
        trash.representedObject = saved.url
        trash.isEnabled = !running
        submenu.addItem(trash)

        entry.submenu = submenu
        return entry
    }

    @objc func newMacro() {
        // A fresh model each time; reopening while one is open just brings it forward.
        let model = NewMacroModel(preferring: lastApp)
        WindowHost.shared.show("new", title: "New Macro") {
            NewMacroView(model: model) {
                WindowHost.shared.close("new")
            }
        }
    }

    @objc func showSettings() {
        WindowHost.shared.show("settings", title: "Offhand Settings") {
            SettingsView()
        }
    }

    @objc func runMacro(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        do {
            runs.start(try MacroStore.load(url), key: url.path, file: url)
        } catch {
            Notifier.shared.post("Couldn't read \(url.lastPathComponent)", error.localizedDescription)
        }
    }

    @objc func stopMacro(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        runs.stop(url.path)
    }

    @objc func stopAll() {
        runs.stopAll()
    }

    @objc func editMacro(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        // .json often opens in Xcode; TextEdit is lighter for a quick tweak.
        if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func revealMacro(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func trashMacro(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}
