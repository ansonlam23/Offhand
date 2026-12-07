import Foundation

/// Asks an LLM for a replacement when a step's element can't be found.
public protocol StepRepairer: AnyObject {
    func repair(step: Step, error: String, snapshot: UISnapshot, macro: Macro) async throws -> Step
}

public enum RunEvent {
    case log(String)
    case repairing(step: String)
    case repaired(step: String, now: String)
}

public enum RunError: LocalizedError {
    case stepFailed(step: String, what: String, reason: String)
    case timedOut(step: String, condition: String, seconds: Double)
    case repairFailed(step: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .stepFailed(let step, let what, let reason):
            return "Step \(step) (\(what)) failed: \(reason)"
        case .timedOut(let step, let condition, let seconds):
            return "Step \(step) gave up after \(Step.seconds(seconds)) waiting until \(condition)."
        case .repairFailed(let step, let reason):
            return "Step \(step) broke and couldn't be repaired: \(reason)"
        }
    }
}

/// Plays a macro against a driver. Every wait is a cancellable sleep, so stopping is instant.
public final class MacroRunner {
    public private(set) var macro: Macro
    /// Human-readable notes for the end-of-run notification ("Match Found appeared after 7 rounds").
    public private(set) var notes: [String] = []
    public private(set) var repairs: [String] = []

    let driver: Driver
    let repairer: StepRepairer?
    let onEvent: (RunEvent) -> Void

    /// How long a missing element gets to show up before a step counts as failed.
    public var findGrace: TimeInterval = 1.5
    /// How often waits re-check their condition.
    public var pollInterval: TimeInterval = 0.4

    private var repaired: Set<[Int]> = []
    private var foundBefore: Set<[Int]> = []

    enum Flow {
        case next
        case stop
    }

    public init(macro: Macro, driver: Driver, repairer: StepRepairer?, onEvent: @escaping (RunEvent) -> Void = { _ in }) {
        self.macro = macro
        self.driver = driver
        self.repairer = repairer
        self.onEvent = onEvent
    }

    public func run() async throws {
        _ = try await run(macro.steps, prefix: [], inLoop: false)
    }

    func run(_ steps: [Step], prefix: [Int], inLoop: Bool) async throws -> Flow {
        for (index, step) in steps.enumerated() {
            try Task.checkCancellation()
            let path = prefix + [index]
            do {
                if try await run(step, at: path, inLoop: inLoop) == .stop {
                    return .stop
                }
            } catch let error as CancellationError {
                throw error
            } catch let error as RunError {
                throw error
            } catch {
                throw RunError.stepFailed(step: label(path), what: step.summary, reason: error.localizedDescription)
            }
        }
        return .next
    }

    func run(_ step: Step, at path: [Int], inLoop: Bool) async throws -> Flow {
        switch step {
        case .press, .type, .focus:
            try await act(step, at: path, inLoop: inLoop)
        case .key, .wait, .waitFor:
            try await simple(step, at: path)
        case .loop(let loop):
            return try await repeatLoop(loop, at: path)
        case .stop:
            onEvent(.log("Stop step reached."))
            return .stop
        }
        return .next
    }

    /// Element steps, with the missing-element rules:
    ///   optional steps are skipped; a step that worked earlier in this loop is assumed to be
    ///   briefly absent (like a Queue button that turns into Cancel); anything else gets one repair.
    func act(_ step: Step, at path: [Int], inLoop: Bool) async throws {
        let quick = step.isOptional || (inLoop && foundBefore.contains(path))
        var grace = findGrace
        if quick {
            grace = 0
        }
        do {
            try await attempt(step, grace: grace)
            foundBefore.insert(path)
        } catch let error as DriverError where error.isNotFound {
            if quick {
                onEvent(.log("\(step.locator?.summary ?? "Element") isn't there right now; skipping step \(label(path))."))
                return
            }
            try await repair(step, at: path, error: error)
        }
    }

    func attempt(_ step: Step, grace: TimeInterval) async throws {
        let deadline = Date().addingTimeInterval(grace)
        while true {
            do {
                try await simple(step, at: nil)
                return
            } catch let error as DriverError where error.isNotFound && Date() < deadline {
                try await sleep(pollInterval)
            }
        }
    }

    /// Steps that don't involve loops or repair. `path` is nil when called while repairing.
    func simple(_ step: Step, at path: [Int]?) async throws {
        switch step {
        case .press(let locator, _):
            let how = try await driver.press(locator)
            onEvent(.log("Pressed \(locator.summary) (\(how))."))
        case .type(let locator, let text, _):
            try await driver.type(locator, text: text)
            onEvent(.log("Typed into \(locator.summary)."))
        case .focus(let locator, _):
            try await driver.focus(locator)
            onEvent(.log("Focused \(locator.summary)."))
        case .key(let combo):
            let how = try await driver.key(try KeyCombo.parse(combo))
            onEvent(.log("Key \(combo): \(how)."))
        case .wait(let seconds):
            try await sleep(seconds)
        case .waitFor(let condition, let timeout):
            let deadline = Date().addingTimeInterval(timeout)
            while try await !driver.check(condition) {
                if Date() >= deadline {
                    throw RunError.timedOut(step: label(path ?? []), condition: condition.summary, seconds: timeout)
                }
                try await sleep(pollInterval)
            }
        case .loop, .stop:
            break
        }
    }

    func repeatLoop(_ loop: Loop, at path: [Int]) async throws -> Flow {
        var rounds = 0
        while rounds < loop.maxIterations {
            if let until = loop.until, try await driver.check(until) {
                notes.append("Done after \(rounds) \(Self.rounds(rounds)): \(until.summary).")
                return .next
            }
            if try await run(loop.steps, prefix: path, inLoop: true) == .stop {
                return .stop
            }
            rounds += 1
            if rounds < loop.maxIterations || loop.until != nil {
                try await pause(loop.interval, until: loop.until)
            }
        }
        if let until = loop.until {
            if try await driver.check(until) {
                notes.append("Done after \(rounds) \(Self.rounds(rounds)): \(until.summary).")
            } else {
                notes.append("Stopped after \(rounds) \(Self.rounds(rounds)) (the limit) without seeing \(until.summary).")
            }
        } else {
            notes.append("Repeated \(rounds) \(Self.rounds(rounds)).")
        }
        return .next
    }

    /// Waits out a loop interval, but leaves early once the loop's condition is met.
    func pause(_ seconds: Double, until: Condition?) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            try await sleep(min(pollInterval, deadline.timeIntervalSinceNow))
            if let until, try await driver.check(until) {
                return
            }
        }
    }

    func repair(_ step: Step, at path: [Int], error: DriverError) async throws {
        let stepLabel = label(path)
        guard let repairer else {
            throw RunError.stepFailed(step: stepLabel, what: step.summary, reason: (error.errorDescription ?? "") + " No LLM is set up, so it couldn't be repaired.")
        }
        if repaired.contains(path) {
            throw RunError.stepFailed(step: stepLabel, what: step.summary, reason: error.errorDescription ?? "")
        }
        repaired.insert(path)
        onEvent(.repairing(step: "Step \(stepLabel): \(step.summary)"))

        let fixed: Step
        do {
            let snapshot = try await driver.snapshot()
            fixed = try await repairer.repair(step: step, error: error.errorDescription ?? "", snapshot: snapshot, macro: macro)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw RunError.repairFailed(step: stepLabel, reason: error.localizedDescription)
        }

        do {
            try await attempt(fixed, grace: findGrace)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw RunError.repairFailed(step: stepLabel, reason: "the new version (\(fixed.summary)) failed too: \(error.localizedDescription)")
        }
        macro.replaceStep(at: path, with: fixed)
        foundBefore.insert(path)
        repairs.append("Step \(stepLabel): \(step.summary) → \(fixed.summary)")
        onEvent(.repaired(step: "Step \(stepLabel)", now: fixed.summary))
    }

    func sleep(_ seconds: Double) async throws {
        if seconds > 0 {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    }

    func label(_ path: [Int]) -> String {
        path.map { String($0 + 1) }.joined(separator: ".")
    }

    static func rounds(_ n: Int) -> String {
        if n == 1 {
            return "round"
        }
        return "rounds"
    }
}
