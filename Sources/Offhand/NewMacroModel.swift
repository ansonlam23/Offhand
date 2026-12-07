import AppKit
import OffhandCore

enum TargetChoice: Hashable {
    case app(pid_t)
    case tab(String)
}

@MainActor
final class NewMacroModel: ObservableObject {
    @Published var apps: [NSRunningApplication] = []
    @Published var tabs: [ChromeTab] = []
    @Published var chromeRunning = false
    @Published var choice: TargetChoice?

    @Published var instruction = ""
    @Published var busy = ""
    @Published var error = ""

    @Published var name = ""
    @Published var json = "" {
        didSet { reparse() }
    }
    @Published var outline: [String] = []
    @Published var warning: String?
    @Published var jsonProblem: String?
    var draft: Macro?
    /// Set once saved, so Save again overwrites the same file.
    var savedURL: URL?
    let runKey = "draft-" + UUID().uuidString

    init(preferring app: NSRunningApplication?) {
        refreshTargets()
        if let app, app.bundleIdentifier != Chrome.bundleID {
            choice = .app(app.processIdentifier)
        }
    }

    func refreshTargets() {
        apps = RunningApps.regular().filter { $0.bundleIdentifier != Chrome.bundleID }
        Task {
            chromeRunning = await Chrome.isRunning()
            if chromeRunning {
                tabs = (try? await Chrome.tabs()) ?? []
            } else {
                tabs = []
            }
            if choice == nil, let first = tabs.first {
                choice = .tab(first.id)
            }
        }
    }

    func openChrome() {
        busy = "Starting Chrome…"
        Task {
            do {
                try await Chrome.ensureRunning()
                refreshTargets()
            } catch {
                self.error = error.localizedDescription
            }
            busy = ""
        }
    }

    var canGenerate: Bool {
        choice != nil && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && busy.isEmpty
    }

    func generate() {
        guard let choice else { return }
        let instruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        error = ""
        Task {
            do {
                let provider = try LLMSettings.makeProvider()
                busy = "Reading the target…"
                let (snapshot, target) = try await capture(choice)
                busy = "Asking \(provider.kind.displayName) (\(provider.model))…"
                let made = try await provider.generateMacro(instruction: instruction, snapshot: snapshot, target: target)
                show(made.macro)
                warning = made.warning
            } catch {
                self.error = error.localizedDescription
            }
            busy = ""
        }
    }

    /// AX reads block, so they happen off the main thread.
    func capture(_ choice: TargetChoice) async throws -> (UISnapshot, Target) {
        switch choice {
        case .app(let pid):
            guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else {
                throw DriverError.unavailable("That app has quit.")
            }
            if !AXPermission.isGranted {
                throw DriverError.unavailable("Offhand needs Accessibility access to read other apps. Use “Grant Accessibility Access…” in the menu.")
            }
            let snapshot = await Task.detached { RunningApps.snapshot(of: app) }.value
            return (snapshot, .app(name: app.localizedName ?? "App", bundleID: app.bundleIdentifier))
        case .tab(let id):
            guard let tab = tabs.first(where: { $0.id == id }) else {
                throw DriverError.unavailable("That tab is gone. Press Refresh.")
            }
            let page = try await ChromePage.connect(tab)
            defer { page.close() }
            return (try await page.snapshot(), .chrome(url: tab.url))
        }
    }

    func show(_ macro: Macro) {
        draft = macro
        name = macro.name
        if let data = try? macro.encoded() {
            json = String(decoding: data, as: UTF8.self)
        }
    }

    /// The JSON box is the source of truth, so hand edits show up in the preview.
    func reparse() {
        guard !json.isEmpty else {
            outline = []
            return
        }
        do {
            let macro = try Macro.decode(Data(json.utf8))
            draft = macro
            outline = Step.outline(macro.steps)
            jsonProblem = nil
        } catch {
            jsonProblem = error.localizedDescription
        }
    }

    var finished: Macro? {
        guard var macro = draft, jsonProblem == nil else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            macro.name = trimmed
        }
        return macro
    }

    func save() -> Bool {
        guard let macro = finished else { return false }
        do {
            savedURL = try MacroStore.save(macro, to: savedURL)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func run() {
        guard let macro = finished else { return }
        RunManager.shared.start(macro, key: savedURL?.path ?? runKey, file: savedURL)
    }
}
