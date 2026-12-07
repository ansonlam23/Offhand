import AppKit
import OffhandCore

let usage = """
offhandctl: poke at Offhand's pieces from the terminal.

  apps                              list running apps
  tree <app> [--lines N]            print the snapshot the LLM would see

<app> is a name ("Calculator"), a bundle id, or a pid.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else {
    print(usage)
    exit(0)
}
args.removeFirst()

func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}

func requireApp(_ query: String?) -> NSRunningApplication {
    guard let query else { fail(usage) }
    guard let app = RunningApps.find(query) else { fail("No running app matches \"\(query)\".") }
    return app
}

if !AXPermission.isGranted && command != "apps" {
    fail("This terminal doesn't have Accessibility access. Add it under System Settings › Privacy & Security › Accessibility.")
}

switch command {
case "apps":
    for app in RunningApps.regular() {
        print("\(app.processIdentifier)\t\(app.localizedName ?? "?")\t\(app.bundleIdentifier ?? "")")
    }

case "tree":
    let lines = Int(option("--lines") ?? "") ?? 400
    let app = requireApp(args.first)
    let started = Date()
    let snapshot = RunningApps.snapshot(of: app, maxLines: lines)
    print(snapshot.text)
    let ms = Int(Date().timeIntervalSince(started) * 1000)
    FileHandle.standardError.write("\n\(snapshot.lines.count) lines, \(ms) ms\n".data(using: .utf8)!)

default:
    print(usage)
    exit(1)
}
