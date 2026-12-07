import Foundation
import OffhandCore

/// `offhandctl chrome …`
func chromeCommand(_ args: [String]) async {
    var args = args
    guard let sub = args.first else { fail(usage) }
    args.removeFirst()

    func option(_ name: String) -> String? {
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        let value = args[i + 1]
        args.removeSubrange(i...(i + 1))
        return value
    }

    do {
        switch sub {
        case "open":
            try await Chrome.ensureRunning()
            if let url = args.first {
                let tab = try await Chrome.openTab(url)
                print("Opened \(tab.url)")
            } else {
                print("Offhand's Chrome is listening on port \(Chrome.port)")
            }

        case "tabs":
            for (index, tab) in try await Chrome.tabs().enumerated() {
                print("\(index + 1)\t\(tab.title)\t\(tab.url)")
            }

        case "profiles":
            for profile in ChromeImport.profiles() {
                var line = "\(profile.folder)\t\(profile.name)"
                if profile.lastUsed {
                    line += "\t(last used)"
                }
                print(line)
            }

        case "import":
            guard let query = args.first else { fail("Say which profile: a name or folder from `offhandctl chrome profiles`.") }
            guard let profile = ChromeImport.find(query) else { fail("No Chrome profile called \"\(query)\".") }
            print("Copying “\(profile.name)”. This can take a minute…")
            print(try await ChromeImport.copy(profile))

        default:
            let selector = option("--selector")
            let role = option("--role")
            guard let query = args.first else { fail(usage) }
            let page = try await ChromePage.connect(try await pickTab(query))
            defer { page.close() }

            func locator(at index: Int) -> Locator {
                var title: String?
                if args.count > index {
                    title = args[index]
                }
                return Locator(role: role, title: title, selector: selector)
            }

            switch sub {
            case "tree":
                print(try await page.snapshot().text)
            case "press":
                let how = try await page.press(locator(at: 1))
                print("Pressed via \(how)")
            case "type":
                guard args.count > 1 else { fail(usage) }
                try await page.type(locator(at: 2), text: args[1])
                print("Typed")
            case "key":
                guard args.count > 1 else { fail(usage) }
                try await page.key(try KeyCombo.parse(args[1]))
                print("Sent \(args[1])")
            case "text":
                guard args.count > 1 else { fail(usage) }
                print(try await page.hasText(args[1]))
            case "exists":
                print(try await page.exists(locator(at: 1)))
            default:
                fail(usage)
            }
        }
    } catch {
        fail(error.localizedDescription)
    }
}

/// A tab by its number in `chrome tabs`, or by a piece of its URL or title.
func pickTab(_ query: String) async throws -> ChromeTab {
    let tabs = try await Chrome.tabs()
    if let n = Int(query), n >= 1, n <= tabs.count {
        return tabs[n - 1]
    }
    let lower = query.lowercased()
    guard let tab = tabs.first(where: { $0.url.lowercased().contains(lower) || $0.title.lowercased().contains(lower) }) else {
        fail("No tab matches \"\(query)\". Try `offhandctl chrome tabs`.")
    }
    return tab
}
