import Foundation

public struct ChromeProfile: Identifiable {
    /// The folder inside Chrome's data directory, like "Default" or "Profile 1".
    public let folder: String
    /// The name Chrome shows for it, like "Person 1".
    public let name: String
    public let lastUsed: Bool

    public var id: String { folder }
}

/// Copies one of your own Chrome profiles into Offhand's Chrome so you're already signed
/// in to sites there. Your profile is only read, never changed. On a Mac every Chrome
/// profile encrypts cookies and saved passwords with the same Keychain key, so the
/// copies keep working. It's a snapshot: copy again later to pick up newer logins.
public enum ChromeImport {
    static var yourChrome: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome")
    }

    static var destination: URL {
        Paths.chromeProfile.appendingPathComponent("Default")
    }

    /// Offline caches and sites' sandboxed file storage are most of a profile's size, and
    /// logins don't depend on them. Sessions stays behind so your open tabs don't reopen
    /// in Offhand's window. A leading slash means only at the top of the profile.
    static let skipped = [
        "/Cache", "/Code Cache", "/GPUCache", "/DawnCache", "/DawnGraphiteCache", "/DawnWebGPUCache",
        "/GrShaderCache", "/GraphiteDawnCache", "/ShaderCache", "/File System", "/Sessions", "/blob_storage",
        "/optimization_guide_hint_cache_store", "/optimization_guide_model_metadata_store", "/Download Service",
        "CacheStorage", "ScriptCache",
    ]

    public static func profiles() -> [ChromeProfile] {
        let stateFile = yourChrome.appendingPathComponent("Local State")
        guard let data = try? Data(contentsOf: stateFile),
              let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = state["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any] else { return [] }
        let lastUsed = profile["last_used"] as? String

        var found: [ChromeProfile] = []
        for (folder, value) in cache {
            let info = value as? [String: Any]
            var name = folder
            if let shown = info?["name"] as? String, !shown.isEmpty {
                name = shown
            }
            found.append(ChromeProfile(folder: folder, name: name, lastUsed: folder == lastUsed))
        }
        // Default first, then Profile 1, Profile 2…
        return found.sorted { $0.folder.localizedStandardCompare($1.folder) == .orderedAscending }
    }

    public static func find(_ query: String) -> ChromeProfile? {
        let all = profiles()
        let wanted = query.lowercased()
        if let byFolder = all.first(where: { $0.folder.lowercased() == wanted }) {
            return byFolder
        }
        return all.first { $0.name.lowercased() == wanted }
    }

    /// Closes Offhand's Chrome, moves its old profile to the Trash, and copies yours in.
    /// Returns a note for the person, including any problem with the copy.
    public static func copy(_ profile: ChromeProfile) async throws -> String {
        let source = yourChrome.appendingPathComponent(profile.folder)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw DriverError.unavailable("Couldn't find the “\(profile.name)” profile at \(source.path).")
        }

        try await Chrome.quit()
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.trashItem(at: destination, resultingItemURL: nil)
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        var arguments = ["-a"]
        for pattern in skipped {
            arguments += ["--exclude", pattern]
        }
        // The trailing slash copies the folder's contents rather than the folder itself.
        arguments += [source.path + "/", destination.path + "/"]
        let (status, _, errors) = try await run("/usr/bin/rsync", arguments)
        if status != 0 {
            throw DriverError.failed("Copying the profile failed: \(errors.prefix(300))")
        }

        var note = "Copied “\(profile.name)” into Offhand's Chrome. Your own Chrome wasn't changed."
        if let problem = await damagedDatabase() {
            note += " But \(problem) looks half-written, probably because Chrome was saving it during the copy. Quit Chrome and copy again."
        }
        return note
    }

    /// Chrome keeps writing cookies while it runs, so check the copies open cleanly.
    static func damagedDatabase() async -> String? {
        for name in ["Cookies", "Login Data"] {
            let file = destination.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            // quick_check prints "ok" for a sound database and a list of problems otherwise.
            let result = try? await run("/usr/bin/sqlite3", [file.path, "PRAGMA quick_check;"])
            if result?.1.trimmingCharacters(in: .whitespacesAndNewlines) != "ok" {
                return "the copied \(name) file"
            }
        }
        return nil
    }

    /// Runs a tool off the main thread and returns its exit status, output and errors.
    /// Errors go to a file so a chatty tool can't fill a pipe and stall.
    static func run(_ tool: String, _ arguments: [String]) async throws -> (Int32, String, String) {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            let output = Pipe()
            let errorFile = FileManager.default.temporaryDirectory.appendingPathComponent("offhand-\(UUID().uuidString).err")
            FileManager.default.createFile(atPath: errorFile.path, contents: nil)
            let errors = try FileHandle(forWritingTo: errorFile)
            defer { try? FileManager.default.removeItem(at: errorFile) }
            process.standardOutput = output
            process.standardError = errors
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            try? errors.close()
            let errorText = (try? String(contentsOf: errorFile, encoding: .utf8)) ?? ""
            return (process.terminationStatus, String(decoding: data, as: UTF8.self), errorText)
        }.value
    }
}
