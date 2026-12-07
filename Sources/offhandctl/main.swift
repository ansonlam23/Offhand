import AppKit
import OffhandCore

let usage = """
offhandctl: poke at Offhand's pieces from the terminal.

  apps                              list running apps
  tree <app> [--lines N]            print the snapshot the LLM would see
  press <app> [title] [--role R] [--id I] [--path P]
  type <app> <text> [title] [--role R] [--id I] [--path P]
  read <app> [title] [--role R] [--id I] [--path P]
  key <app> <combo>                 e.g. "cmd+s", "return"

  run <file.json | saved name>      play a macro (Ctrl-C stops it)
  generate (--app <app> | --tab <tab>) "instruction" [--save]
  llm-test                          check the configured provider's key and model

  run, generate and llm-test take --provider (openrouter, claude, openai, ollama) and
  --model to override the app's settings. Keys come from OFFHAND_<PROVIDER>_KEY
  (or the usual ANTHROPIC_API_KEY, OPENAI_API_KEY, OPENROUTER_API_KEY), then the Keychain.

  chrome open [url]                 start Offhand's Chrome profile (and open a tab)
  chrome tabs                       list tabs
  chrome profiles                   list your own Chrome profiles
  chrome import <profile>           copy one into Offhand's Chrome (yours isn't changed)
  chrome tree <tab>                 page snapshot
  chrome press <tab> [title] [--selector S] [--role R]
  chrome type <tab> <text> [title] [--selector S] [--role R]
  chrome key <tab> <combo>
  chrome text <tab> <text>          does the page show this text?
  chrome exists <tab> [title] [--selector S]

<tab> is its number from `chrome tabs`, or part of its URL or title.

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

if !AXPermission.isGranted && !["apps", "chrome", "run", "llm-test"].contains(command) {
    fail("This terminal doesn't have Accessibility access. Add it under System Settings › Privacy & Security › Accessibility.")
}

func locatorFromArgs(titleAt index: Int) -> Locator {
    let role = option("--role")
    let id = option("--id")
    let path = option("--path")
    var title: String?
    if args.count > index {
        title = args[index]
    }
    let locator = Locator(id: id, role: role, title: title, path: path)
    if locator.isEmpty {
        fail("Say which element: a title, --role, --id or --path.")
    }
    return locator
}

func match(_ locator: Locator, in app: NSRunningApplication) -> AXMatch {
    guard let found = AXLocate.find(locator, in: .application(app.processIdentifier)) else {
        fail("Couldn't find \(locator.summary) in \(app.localizedName ?? "the app").")
    }
    return found
}

func mouse() -> CGPoint {
    CGEvent(source: nil)?.location ?? .zero
}

switch command {
case "chrome":
    await chromeCommand(args)

case "run":
    await runCommand(args)

case "generate":
    await generateCommand(args)

case "llm-test":
    await llmTestCommand(args)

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

case "press":
    let app = requireApp(args.first)
    let locator = locatorFromArgs(titleAt: 1)
    let before = mouse()
    let found = match(locator, in: app)
    do {
        let action = try AXActions.press(found)
        print("Pressed \(found.summary) with \(action) (\(found.path))")
    } catch {
        fail(error.localizedDescription)
    }
    print("Cursor before \(before), after \(mouse())")

case "type":
    let app = requireApp(args.first)
    guard args.count > 1 else { fail(usage) }
    let text = args[1]
    let found = match(locatorFromArgs(titleAt: 2), in: app)
    do {
        try AXActions.setText(found, text)
        print("Typed into \(found.summary). Value is now: \(AXActions.readValue(found) ?? "?")")
    } catch {
        fail(error.localizedDescription)
    }

case "read":
    let app = requireApp(args.first)
    let found = match(locatorFromArgs(titleAt: 1), in: app)
    print(AXActions.readValue(found) ?? "(no value)")

case "key":
    let app = requireApp(args.first)
    guard args.count > 1 else { fail(usage) }
    do {
        let combo = try KeyCombo.parse(args[1])
        let how = try AXKeys.send(combo, to: .application(app.processIdentifier))
        print("\(combo.display): \(how)")
    } catch {
        fail(error.localizedDescription)
    }

default:
    print(usage)
    exit(1)
}
