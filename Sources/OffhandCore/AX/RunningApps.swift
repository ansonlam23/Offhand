import AppKit

public enum RunningApps {
    /// Apps with a Dock icon, which is what a person thinks of as "running apps".
    public static func regular() -> [NSRunningApplication] {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != me }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    /// Finds an app by pid, bundle id, or name (case-insensitive, exact match first, then prefix).
    public static func find(_ query: String) -> NSRunningApplication? {
        if let pid = pid_t(query), let app = NSRunningApplication(processIdentifier: pid) {
            return app
        }
        let all = NSWorkspace.shared.runningApplications
        if let app = all.first(where: { $0.bundleIdentifier?.lowercased() == query.lowercased() }) {
            return app
        }
        let named = all.filter { $0.activationPolicy != .prohibited }
        if let app = named.first(where: { $0.localizedName?.lowercased() == query.lowercased() }) {
            return app
        }
        return named.first(where: { ($0.localizedName ?? "").lowercased().hasPrefix(query.lowercased()) })
    }

    public static func snapshot(of app: NSRunningApplication, maxLines: Int = 400) -> UISnapshot {
        let name = app.localizedName ?? "App"
        let bundle = app.bundleIdentifier ?? "unknown bundle"
        return AXSnapshot.make(app: .application(app.processIdentifier), header: "App: \(name) (\(bundle))", maxLines: maxLines)
    }
}
