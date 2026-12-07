import Foundation

public struct SavedMacro: Identifiable {
    public let url: URL
    public let macro: Macro?
    /// Set when the file couldn't be read, so the menu can say why.
    public let problem: String?

    public var id: URL { url }

    public var name: String {
        macro?.name ?? url.deletingPathExtension().lastPathComponent
    }
}

/// One JSON file per macro in ~/Library/Application Support/Offhand/macros.
public enum MacroStore {
    public static func all(in folder: URL = Paths.macros) -> [SavedMacro] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .map { url in
                do {
                    return SavedMacro(url: url, macro: try load(url), problem: nil)
                } catch {
                    return SavedMacro(url: url, macro: nil, problem: error.localizedDescription)
                }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func load(_ url: URL) throws -> Macro {
        try Macro.decode(try Data(contentsOf: url))
    }

    /// Writes to `url`, or to a new file named after the macro when `url` is nil.
    @discardableResult
    public static func save(_ macro: Macro, to url: URL? = nil, in folder: URL = Paths.macros) throws -> URL {
        let destination = url ?? freshURL(for: macro.name, in: folder)
        try macro.encoded().write(to: destination, options: .atomic)
        return destination
    }

    static func freshURL(for name: String, in folder: URL) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        let words = name.lowercased().components(separatedBy: allowed.inverted).filter { !$0.isEmpty }
        var slug = words.joined(separator: "-")
        if slug.isEmpty {
            slug = "macro"
        }
        var candidate = folder.appendingPathComponent(slug + ".json")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(slug)-\(n).json")
            n += 1
        }
        return candidate
    }
}
