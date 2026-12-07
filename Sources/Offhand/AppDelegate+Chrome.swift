import AppKit
import OffhandCore

extension AppDelegate {
    func chromeMenu() -> NSMenuItem {
        let menu = NSMenu()
        menu.addItem(item("Open", #selector(openChrome)))
        menu.addItem(.separator())

        let header = NSMenuItem(title: "Copy Logins From Your Chrome", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let profiles = ChromeImport.profiles()
        if profiles.isEmpty {
            let none = NSMenuItem(title: "No Chrome profiles found", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        for profile in profiles {
            var title = profile.name
            if profile.lastUsed {
                title += " (last used)"
            }
            let entry = item(title, #selector(copyChromeProfile(_:)))
            entry.representedObject = profile.folder
            entry.indentationLevel = 1
            entry.isEnabled = !copyingProfile
            menu.addItem(entry)
        }

        let parent = NSMenuItem(title: "Offhand's Chrome", action: nil, keyEquivalent: "")
        parent.submenu = menu
        return parent
    }

    @objc func copyChromeProfile(_ sender: NSMenuItem) {
        guard let folder = sender.representedObject as? String, let profile = ChromeImport.find(folder) else { return }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Copy “\(profile.name)” into Offhand's Chrome?"
        alert.informativeText = """
        You'll stay signed in to the same websites, with your saved passwords, history and bookmarks. Your own Chrome profile is only read, never changed. Extensions (wallets included), autofill and Chrome's own Google sign-in aren't copied.

        Both Chromes share those website sessions, so logging out of a site in one logs you out in the other.

        Offhand's Chrome will close, and whatever it has now goes to the Trash. Other programs on this Mac can control Offhand's Chrome through its debugging port, and that includes these logins.
        """
        alert.addButton(withTitle: "Copy")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        copyingProfile = true
        Notifier.shared.post("Copying “\(profile.name)”", "This can take a minute. Offhand will let you know when it's done.")
        Task {
            do {
                let note = try await ChromeImport.copy(profile)
                Notifier.shared.post("Offhand's Chrome is ready", note)
            } catch {
                Notifier.shared.post("Couldn't copy the profile", error.localizedDescription)
            }
            copyingProfile = false
        }
    }
}
