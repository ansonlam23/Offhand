import AppKit
import OffhandCore

/// --provider and --model override the app's settings for one command.
func providerFromArgs(_ args: inout [String]) -> LLMProvider {
    var kind: ProviderKind?
    if let i = args.firstIndex(of: "--provider"), i + 1 < args.count {
        guard let parsed = ProviderKind(rawValue: args[i + 1]) else {
            fail("--provider must be one of: \(ProviderKind.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        kind = parsed
        args.removeSubrange(i...(i + 1))
    }
    var model: String?
    if let i = args.firstIndex(of: "--model"), i + 1 < args.count {
        model = args[i + 1]
        args.removeSubrange(i...(i + 1))
    }
    do {
        return try LLMSettings.makeProvider(kind, model: model)
    } catch {
        fail(error.localizedDescription)
    }
}

/// offhandctl llm-test
func llmTestCommand(_ args: [String]) async {
    var args = args
    let provider = providerFromArgs(&args)
    do {
        print("\(provider.kind.displayName) · \(provider.model): " + (try await provider.testConnection()))
    } catch {
        fail(error.localizedDescription)
    }
}

/// offhandctl generate (--app <app> | --tab <tab>) "instruction" [--save]
func generateCommand(_ args: [String]) async {
    var args = args
    let provider = providerFromArgs(&args)
    var save = false
    if let i = args.firstIndex(of: "--save") {
        save = true
        args.remove(at: i)
    }

    do {
        var snapshot: UISnapshot
        var target: Target
        if let i = args.firstIndex(of: "--app"), i + 1 < args.count {
            guard let app = RunningApps.find(args[i + 1]) else { fail("No running app matches \"\(args[i + 1])\".") }
            args.removeSubrange(i...(i + 1))
            snapshot = RunningApps.snapshot(of: app)
            target = .app(name: app.localizedName ?? "App", bundleID: app.bundleIdentifier)
        } else if let i = args.firstIndex(of: "--tab"), i + 1 < args.count {
            let tab = try await pickTab(args[i + 1])
            args.removeSubrange(i...(i + 1))
            let page = try await ChromePage.connect(tab)
            snapshot = try await page.snapshot()
            page.close()
            target = .chrome(url: tab.url)
        } else {
            fail("Say what to target with --app <app> or --tab <tab>.")
        }
        guard let instruction = args.first else { fail("Give the instruction in quotes.") }

        print("Asking \(provider.kind.displayName) (\(provider.model))…")
        let started = Date()
        let draft = try await provider.generateMacro(instruction: instruction, snapshot: snapshot, target: target)
        print(String(format: "Took %.1fs. The prompt and reply are in %@", Date().timeIntervalSince(started), LLMLog.url.path))
        print("\n\(draft.macro.name)")
        for line in Step.outline(draft.macro.steps) {
            print("  " + line)
        }
        if let warning = draft.warning {
            print("\nWarning: \(warning)")
        }
        print("\n" + String(decoding: try draft.macro.encoded(), as: UTF8.self))
        if save {
            print("\nSaved to \(try MacroStore.save(draft.macro).path)")
        }
    } catch {
        fail(error.localizedDescription)
    }
}
