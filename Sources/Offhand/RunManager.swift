import Foundation
import OffhandCore

/// Keeps track of running macros so the menu and the stop hotkey can reach them.
@MainActor
final class RunManager: ObservableObject {
    static let shared = RunManager()

    struct Running {
        let name: String
        let task: Task<Void, Never>
    }

    enum Outcome: Sendable {
        case finished(notes: [String], repairs: [String])
        case stopped
        case failed(String)
    }

    @Published private(set) var running: [String: Running] = [:]
    var onChange: () -> Void = {}

    var isAnythingRunning: Bool {
        !running.isEmpty
    }

    func isRunning(_ key: String) -> Bool {
        running[key] != nil
    }

    /// `key` identifies the run (the file path for saved macros). `file` is where
    /// repaired steps get saved back to; drafts pass nil.
    func start(_ macro: Macro, key: String, file: URL?) {
        if running[key] != nil {
            return
        }
        let repairer = Repairers.current()
        let task = Task.detached {
            let outcome = await RunManager.perform(macro, file: file, repairer: repairer)
            await MainActor.run {
                RunManager.shared.finished(key, name: macro.name, outcome: outcome)
            }
        }
        running[key] = Running(name: macro.name, task: task)
        onChange()
    }

    func stop(_ key: String) {
        running[key]?.task.cancel()
    }

    func stopAll() {
        let count = running.count
        for run in running.values {
            run.task.cancel()
        }
        if count > 0 {
            RunLog.write("Stop-all hotkey: stopping \(count) macro(s).")
        }
    }

    private func finished(_ key: String, name: String, outcome: Outcome) {
        running[key] = nil
        onChange()
        switch outcome {
        case .finished(let notes, let repairs):
            var body = notes.joined(separator: " ")
            if body.isEmpty {
                body = "All steps done."
            }
            if !repairs.isEmpty {
                body += " Repaired and saved: " + repairs.joined(separator: "; ")
            }
            Notifier.shared.post("“\(name)” finished", body)
        case .stopped:
            Notifier.shared.post("Stopped “\(name)”", "It was stopped before it finished.")
        case .failed(let reason):
            Notifier.shared.post("“\(name)” failed", reason)
        }
    }

    nonisolated static func perform(_ macro: Macro, file: URL?, repairer: StepRepairer?) async -> Outcome {
        RunLog.write("▶ \(macro.name) on \(macro.target.summary)")
        var runner: MacroRunner?
        var outcome: Outcome

        do {
            let driver = try await Drivers.connect(to: macro.target)
            defer { driver.close() }
            let r = MacroRunner(macro: macro, driver: driver, repairer: repairer) { event in
                RunManager.report(event, macro: macro.name)
            }
            runner = r
            try await r.run()
            outcome = .finished(notes: r.notes, repairs: r.repairs)
        } catch is CancellationError {
            outcome = .stopped
        } catch {
            outcome = .failed(error.localizedDescription)
        }

        // Keep repairs even when the run was stopped or failed later on.
        if let runner, !runner.repairs.isEmpty, let file {
            do {
                try MacroStore.save(runner.macro, to: file)
                RunLog.write("Saved repaired steps to \(file.lastPathComponent).")
            } catch {
                RunLog.write("Couldn't save the repaired macro: \(error.localizedDescription)")
            }
        }

        switch outcome {
        case .finished(let notes, _):
            RunLog.write("■ \(macro.name) finished. \(notes.joined(separator: " "))")
        case .stopped:
            RunLog.write("■ \(macro.name) stopped.")
        case .failed(let reason):
            RunLog.write("■ \(macro.name) failed: \(reason)")
        }
        return outcome
    }

    nonisolated static func report(_ event: RunEvent, macro: String) {
        switch event {
        case .log(let line):
            RunLog.write("  " + line)
        case .repairing(let step):
            RunLog.write("  Repairing \(step)")
            Task { @MainActor in
                Notifier.shared.post("Repairing a step in “\(macro)”", "\(step) couldn't find its element, so Offhand is asking the LLM for a fix.")
            }
        case .repaired(let step, let now):
            RunLog.write("  \(step) now: \(now)")
        }
    }
}

/// Placeholder until the LLM providers land: no repairs.
/// Repairs go to whichever provider Settings points at, if it's ready to use.
enum Repairers {
    static func current() -> StepRepairer? {
        guard let provider = try? LLMSettings.makeProvider() else { return nil }
        return LLMRepairer(provider: provider)
    }
}
