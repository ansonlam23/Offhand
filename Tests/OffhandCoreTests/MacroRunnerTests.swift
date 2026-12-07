import XCTest
@testable import OffhandCore

/// A pretend target: a "Queue" button that shows "Match Found" after a few presses.
final class FakeDriver: Driver {
    var present: Set<String> = ["Queue"]
    var presses: [String] = []
    var matchAfter = 3
    var hideQueueAfterFirstPress = false

    func press(_ locator: Locator) async throws -> String {
        guard let title = locator.title, present.contains(title) else { throw DriverError.notFound(locator) }
        presses.append(title)
        if hideQueueAfterFirstPress {
            present.remove("Queue")
        }
        return "fake"
    }
    func type(_ locator: Locator, text: String) async throws {}
    func focus(_ locator: Locator) async throws {}
    func key(_ combo: KeyCombo) async throws -> String { "fake" }
    func check(_ condition: Condition) async throws -> Bool {
        switch condition {
        case .textAppears(let text):
            return text == "Match Found" && presses.count >= matchAfter
        case .exists(let locator):
            return present.contains(locator.title ?? "")
        default:
            return false
        }
    }
    func snapshot() async throws -> UISnapshot {
        UISnapshot(header: "fake", lines: present.sorted(), refs: [:])
    }
    func close() {}
}

final class FakeRepairer: StepRepairer {
    var calls = 0
    var answer: Step

    init(answer: Step) {
        self.answer = answer
    }

    func repair(step: Step, error: String, snapshot: UISnapshot, macro: Macro) async throws -> Step {
        calls += 1
        return answer
    }
}

final class MacroRunnerTests: XCTestCase {
    func runner(_ steps: [Step], driver: FakeDriver, repairer: StepRepairer? = nil) -> MacroRunner {
        let macro = Macro(name: "test", target: .chrome(url: "https://example.com"), steps: steps)
        let runner = MacroRunner(macro: macro, driver: driver, repairer: repairer)
        runner.findGrace = 0.05
        runner.pollInterval = 0.005
        return runner
    }

    func queueLoop(max: Int = 50) -> Step {
        .loop(Loop(steps: [.press(Locator(title: "Queue"))], until: .textAppears("Match Found"), interval: 0.01, maxIterations: max))
    }

    func testLoopsUntilTheTextAppears() async throws {
        let driver = FakeDriver()
        let r = runner([queueLoop()], driver: driver)
        try await r.run()
        XCTAssertEqual(driver.presses.count, 3)
        XCTAssertEqual(r.notes, ["Done after 3 rounds: the text “Match Found” appears."])
    }

    func testLoopGivesUpAtItsLimit() async throws {
        let driver = FakeDriver()
        driver.matchAfter = 100
        let r = runner([queueLoop(max: 4)], driver: driver)
        try await r.run()
        XCTAssertEqual(driver.presses.count, 4)
        XCTAssertTrue(r.notes[0].hasPrefix("Stopped after 4 rounds (the limit)"))
    }

    func testButtonThatWorkedEarlierInTheLoopIsAllowedToVanish() async throws {
        let driver = FakeDriver()
        driver.hideQueueAfterFirstPress = true
        driver.matchAfter = 1
        let repairer = FakeRepairer(answer: .stop)
        let r = runner([.loop(Loop(steps: [.press(Locator(title: "Queue"))], interval: 0.01, maxIterations: 3))], driver: driver, repairer: repairer)
        try await r.run()
        XCTAssertEqual(driver.presses, ["Queue"])
        XCTAssertEqual(repairer.calls, 0)
    }

    func testMissingElementGetsRepairedOnceAndSaved() async throws {
        let driver = FakeDriver()
        driver.present = ["Join queue"]
        let repairer = FakeRepairer(answer: .press(Locator(title: "Join queue")))
        let r = runner([.press(Locator(title: "Queue"))], driver: driver, repairer: repairer)
        try await r.run()
        XCTAssertEqual(repairer.calls, 1)
        XCTAssertEqual(driver.presses, ["Join queue"])
        XCTAssertEqual(r.macro.steps, [.press(Locator(title: "Join queue"))])
        XCTAssertEqual(r.repairs.count, 1)
    }

    func testFailedRepairStopsTheRun() async throws {
        let driver = FakeDriver()
        driver.present = []
        let repairer = FakeRepairer(answer: .press(Locator(title: "Still wrong")))
        let r = runner([.press(Locator(title: "Queue"))], driver: driver, repairer: repairer)
        do {
            try await r.run()
            XCTFail("should have thrown")
        } catch let error as RunError {
            XCTAssertTrue(error.localizedDescription.hasPrefix("Step 1 broke and couldn't be repaired"))
        }
        XCTAssertEqual(repairer.calls, 1)
    }

    func testOptionalStepsAreSkipped() async throws {
        let driver = FakeDriver()
        let r = runner([.press(Locator(title: "Accept cookies"), optional: true), .press(Locator(title: "Queue"))], driver: driver)
        try await r.run()
        XCTAssertEqual(driver.presses, ["Queue"])
    }

    func testWaitForTimesOut() async throws {
        let driver = FakeDriver()
        let r = runner([.waitFor(.textAppears("Match Found"), timeout: 0.05)], driver: driver)
        do {
            try await r.run()
            XCTFail("should have timed out")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Step 1 gave up after 0.1 seconds waiting until the text “Match Found” appears.")
        }
    }

    func testStopEndsEverything() async throws {
        let driver = FakeDriver()
        let r = runner([.stop, .press(Locator(title: "Queue"))], driver: driver)
        try await r.run()
        XCTAssertTrue(driver.presses.isEmpty)
    }

    func testCancellingStopsALongWaitRightAway() async throws {
        let driver = FakeDriver()
        let r = runner([.wait(seconds: 60)], driver: driver)
        let task = Task { try await r.run() }
        try await Task.sleep(nanoseconds: 50_000_000)
        let started = Date()
        task.cancel()
        do {
            try await task.value
            XCTFail("should have been cancelled")
        } catch is CancellationError {
            XCTAssertLessThan(Date().timeIntervalSince(started), 0.5)
        }
    }
}
