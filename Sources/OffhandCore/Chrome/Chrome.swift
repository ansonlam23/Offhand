import AppKit
import Foundation

public struct ChromeTab: Decodable, Identifiable, Hashable {
    public let id: String
    public let type: String
    public let title: String
    public let url: String
    public let webSocketDebuggerUrl: String?

    public var host: String {
        URL(string: url)?.host ?? url
    }
}

/// Offhand drives its own Chrome profile (under Application Support) with the
/// DevTools port open, so your everyday Chrome is left alone and logins in this
/// profile stick around between runs.
public enum Chrome {
    public static let bundleID = "com.google.Chrome"

    public static var port: Int {
        let saved = Settings.defaults.integer(forKey: "chromePort")
        if saved > 0 {
            return saved
        }
        return 9333
    }

    static var base: URL {
        URL(string: "http://127.0.0.1:\(port)")!
    }

    static var launchArguments: [String] {
        [
            "--remote-debugging-port=\(port)",
            "--user-data-dir=\(Paths.chromeProfile.path)",
            "--no-first-run",
            "--no-default-browser-check",
            // Keep pages ticking at full speed while they're hidden behind other windows.
            "--disable-background-timer-throttling",
            "--disable-backgrounding-occluded-windows",
            "--disable-renderer-backgrounding",
        ]
    }

    public static func isRunning() async -> Bool {
        var request = URLRequest(url: base.appendingPathComponent("json/version"))
        request.timeoutInterval = 1
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    /// Starts Offhand's Chrome unless it's already listening, and waits for the port.
    public static func ensureRunning() async throws {
        if await isRunning() {
            return
        }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw DriverError.unavailable("Google Chrome isn't installed.")
        }
        let config = NSWorkspace.OpenConfiguration()
        // Without this, macOS would just focus your normal Chrome if it's open.
        config.createsNewApplicationInstance = true
        config.arguments = launchArguments
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: config)

        for _ in 0..<80 {
            if await isRunning() {
                return
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw DriverError.unavailable("Chrome started, but its debugging port (\(port)) never answered.")
    }

    /// Chrome holds this link in its data folder for as long as it's running.
    static var isProfileOpen: Bool {
        let lock = Paths.chromeProfile.appendingPathComponent("SingletonLock")
        return (try? FileManager.default.destinationOfSymbolicLink(atPath: lock.path)) != nil
    }

    /// Closes Offhand's Chrome (never your normal one) and waits until it has let go of
    /// its profile, so the files can be replaced safely.
    public static func quit() async throws {
        if await isRunning() {
            let (data, _) = try await get("json/version")
            let info = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if let address = info?["webSocketDebuggerUrl"] as? String, let url = URL(string: address) {
                let browser = CDPSession(url: url)
                _ = try? await browser.send("Browser.close", timeout: 5)
                browser.close()
            }
        }
        for _ in 0..<60 {
            if !isProfileOpen {
                return
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw DriverError.unavailable("Offhand's Chrome is still open. Quit that window (the one using Offhand's profile) and try again.")
    }

    /// Normal web page tabs, in Chrome's order (most recently used first).
    public static func tabs() async throws -> [ChromeTab] {
        let (data, _) = try await get("json/list")
        let all = try JSONDecoder().decode([ChromeTab].self, from: data)
        return all.filter { $0.type == "page" && !$0.url.hasPrefix("devtools://") }
    }

    public static func openTab(_ url: String) async throws -> ChromeTab {
        var components = URLComponents(url: base.appendingPathComponent("json/new"), resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = url.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        var request = URLRequest(url: components.url!)
        request.httpMethod = "PUT"
        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode(ChromeTab.self, from: data)
    }

    /// Picks the tab a macro was made for: same URL, then same page, then same site.
    public static func bestTab(for url: String, in tabs: [ChromeTab]) -> ChromeTab? {
        if let exact = tabs.first(where: { $0.url == url }) {
            return exact
        }
        guard let wanted = URL(string: url) else { return nil }
        if let samePage = tabs.first(where: { URL(string: $0.url).map { $0.host == wanted.host && $0.path == wanted.path } ?? false }) {
            return samePage
        }
        return tabs.first(where: { URL(string: $0.url)?.host == wanted.host })
    }

    static func get(_ path: String) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(from: base.appendingPathComponent(path))
        } catch {
            throw DriverError.unavailable("Offhand's Chrome isn't running (nothing on port \(port)).")
        }
    }
}
