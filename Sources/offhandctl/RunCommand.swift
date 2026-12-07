import Foundation
import OffhandCore

/// `offhandctl run <file or name>`: plays a macro and prints what happens.
func runCommand(_ args: [String]) async {
    var args = args
    var repairer = defaultRepairer()
    if args.contains("--provider") || args.contains("--model") {
        repairer = LLMRepairer(provider: providerFromArgs(&args))
    }
    guard let which = args.first else { fail(usage) }
    var file = URL(fileURLWithPath: which)
    if !FileManager.default.fileExists(atPath: file.path) {
        guard let saved = MacroStore.all().first(where: { $0.name.lowercased() == which.lowercased() }) else {
            fail("No macro file or saved macro called \"\(which)\".")
        }
        file = saved.url
    }

    do {
        let macro = try MacroStore.load(file)
        print("Running \(macro.name) on \(macro.target.summary). Ctrl-C stops it.")
        for line in Step.outline(macro.steps) {
            print("  " + line)
        }
        let driver = try await Drivers.connect(to: macro.target)
        defer { driver.close() }

        let runner = MacroRunner(macro: macro, driver: driver, repairer: repairer) { event in
            switch event {
            case .log(let line):
                print("· " + line)
            case .repairing(let step):
                print("! Repairing \(step)")
            case .repaired(let step, let now):
                print("! \(step) is now: \(now)")
            }
        }
        do {
            try await runner.run()
        } catch {
            if !runner.repairs.isEmpty {
                try MacroStore.save(runner.macro, to: file)
            }
            throw error
        }
        if !runner.repairs.isEmpty {
            try MacroStore.save(runner.macro, to: file)
            print("Saved the repaired steps to \(file.lastPathComponent).")
        }
        if !runner.notes.isEmpty {
            print(runner.notes.joined(separator: " "))
        }
        print("Done.")
    } catch {
        fail(error.localizedDescription)
    }
}

/// Repairs use the app's configured provider when it has what it needs.
func defaultRepairer() -> StepRepairer? {
    guard let provider = try? LLMSettings.makeProvider() else { return nil }
    return LLMRepairer(provider: provider)
}
