import Foundation
import OffhandCore

/// `offhandctl run <file or name>`: plays a macro and prints what happens.
func runCommand(_ args: [String]) async {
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

        let runner = MacroRunner(macro: macro, driver: driver, repairer: cliRepairer()) { event in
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
        print(runner.notes.joined(separator: " "))
        print("Done.")
    } catch {
        fail(error.localizedDescription)
    }
}

/// No repairs from the CLI until the LLM providers exist.
func cliRepairer() -> StepRepairer? {
    nil
}
