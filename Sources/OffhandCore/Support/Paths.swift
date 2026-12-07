import Foundation

/// Everything Offhand writes lives under ~/Library/Application Support/Offhand.
public enum Paths {
    public static let appID = "io.github.ansonlam23.offhand"

    public static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ensure(base.appendingPathComponent("Offhand", isDirectory: true))
    }

    public static var macros: URL { ensure(support.appendingPathComponent("macros", isDirectory: true)) }
    public static var logs: URL { ensure(support.appendingPathComponent("logs", isDirectory: true)) }

    /// Chrome's --user-data-dir. Chrome creates it on first launch, so we don't.
    public static var chromeProfile: URL { support.appendingPathComponent("ChromeProfile", isDirectory: true) }

    @discardableResult
    static func ensure(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
