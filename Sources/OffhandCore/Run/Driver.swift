import AppKit
import Foundation

/// What the runner needs from a target, whether it's a native app or a Chrome tab.
public protocol Driver: AnyObject {
    /// Returns a short note on how it pressed (for the run log).
    func press(_ locator: Locator) async throws -> String
    func type(_ locator: Locator, text: String) async throws
    func focus(_ locator: Locator) async throws
    func key(_ combo: KeyCombo) async throws -> String
    func check(_ condition: Condition) async throws -> Bool
    func snapshot() async throws -> UISnapshot
    func close()
}

public enum Drivers {
    public static func connect(to target: Target) async throws -> Driver {
        switch target {
        case .app(let name, let bundleID):
            return try NativeDriver.connect(name: name, bundleID: bundleID)
        case .chrome(let url):
            return try await ChromeDriver.connect(url: url)
        }
    }
}

public final class NativeDriver: Driver {
    let app: NSRunningApplication
    let element: AXElement

    init(app: NSRunningApplication) {
        self.app = app
        element = .application(app.processIdentifier)
    }

    public static func connect(name: String, bundleID: String?) throws -> NativeDriver {
        if !AXPermission.isGranted {
            throw DriverError.unavailable("Offhand needs Accessibility access first.")
        }
        var app: NSRunningApplication?
        if let bundleID {
            app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        }
        if app == nil {
            app = RunningApps.find(name)
        }
        guard let app else {
            throw DriverError.unavailable("\(name) isn't running. Open it (it can stay in the background) and run the macro again.")
        }
        return NativeDriver(app: app)
    }

    func find(_ locator: Locator) throws -> AXMatch {
        if app.isTerminated {
            throw DriverError.unavailable("\(app.localizedName ?? "The app") quit.")
        }
        if let match = AXLocate.find(locator, in: element) {
            return match
        }
        if ScreenLock.isLocked {
            throw DriverError.unavailable(ScreenLock.explanation)
        }
        throw DriverError.notFound(locator)
    }

    public func press(_ locator: Locator) async throws -> String {
        try AXActions.press(try find(locator))
    }

    public func type(_ locator: Locator, text: String) async throws {
        try AXActions.setText(try find(locator), text)
    }

    public func focus(_ locator: Locator) async throws {
        try AXActions.focus(try find(locator))
    }

    public func key(_ combo: KeyCombo) async throws -> String {
        try AXKeys.send(combo, to: element)
    }

    public func check(_ condition: Condition) async throws -> Bool {
        if app.isTerminated {
            throw DriverError.unavailable("\(app.localizedName ?? "The app") quit.")
        }
        switch condition {
        case .exists(let locator):
            return AXLocate.find(locator, in: element) != nil
        case .gone(let locator):
            return AXLocate.find(locator, in: element) == nil
        case .textAppears(let text):
            return AXLocate.textVisible(text, in: element)
        case .textGone(let text):
            return !AXLocate.textVisible(text, in: element)
        }
    }

    public func snapshot() async throws -> UISnapshot {
        RunningApps.snapshot(of: app)
    }

    public func close() {}
}

public final class ChromeDriver: Driver {
    let page: ChromePage

    init(page: ChromePage) {
        self.page = page
    }

    /// Finds the macro's tab in Offhand's Chrome, starting Chrome or opening the page if needed.
    public static func connect(url: String) async throws -> ChromeDriver {
        try await Chrome.ensureRunning()
        var tab = Chrome.bestTab(for: url, in: try await Chrome.tabs())
        var opened = false
        if tab == nil {
            tab = try await Chrome.openTab(url)
            opened = true
        }
        let page = try await ChromePage.connect(tab!)
        if opened {
            try await page.waitForLoad()
        }
        return ChromeDriver(page: page)
    }

    public func press(_ locator: Locator) async throws -> String {
        try await page.press(locator)
    }

    public func type(_ locator: Locator, text: String) async throws {
        try await page.type(locator, text: text)
    }

    public func focus(_ locator: Locator) async throws {
        try await page.focus(locator)
    }

    public func key(_ combo: KeyCombo) async throws -> String {
        try await page.key(combo)
        return "sent \(combo.display) to the page"
    }

    public func check(_ condition: Condition) async throws -> Bool {
        switch condition {
        case .exists(let locator):
            return try await page.exists(locator)
        case .gone(let locator):
            return !(try await page.exists(locator))
        case .textAppears(let text):
            return try await page.hasText(text)
        case .textGone(let text):
            return !(try await page.hasText(text))
        }
    }

    public func snapshot() async throws -> UISnapshot {
        try await page.snapshot()
    }

    public func close() {
        page.close()
    }
}
