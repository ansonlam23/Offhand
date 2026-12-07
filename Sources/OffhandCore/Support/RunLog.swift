import Foundation

/// Appends what macros did to logs/runs.log, so a run that went sideways can be read back.
public enum RunLog {
    private static let queue = DispatchQueue(label: "offhand.runlog")

    public static var url: URL {
        Paths.logs.appendingPathComponent("runs.log")
    }

    public static func write(_ line: String) {
        let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate, .withFullTime])
        let entry = "\(stamp)  \(line)\n"
        queue.async {
            append(entry, to: url)
        }
    }

    static func append(_ text: String, to url: URL) {
        let data = Data(text.utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }
}
