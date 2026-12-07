import Foundation

/// The prompts every provider shares.
enum Prompts {
    static let format = """
    Each step has "do" set to one of these:
    - "press": press or click an element. Needs "element".
    - "type": replace the text in a text field. Needs "element" and "text".
    - "focus": move keyboard focus to an element. Needs "element".
    - "key": press a key or shortcut. Needs "combo", like "return", "escape", "tab", "cmd+s" or "shift+tab".
    - "wait": pause. Needs "seconds".
    - "waitFor": wait until a condition is true. Needs "condition"; "timeout" in seconds is optional (default 10).
    - "loop": repeat "steps" until "until" is true, waiting "interval" seconds between rounds, for at most "maxIterations" rounds. Without "until" it runs exactly maxIterations rounds. Loops can't contain loops.
    - "stop": end the macro early.

    Elements: if the element is in the snapshot, use {"ref": N} with its number and nothing else. If it isn't in the snapshot yet because it shows up later, describe it with "role" and "title" (its visible label), like {"role": "button", "title": "Accept"}. Never invent a ref number.

    Conditions look like {"check": "textAppears", "text": "Match Found"}, {"check": "textGone", "text": "Loading"}, {"check": "exists", "element": {...}} or {"check": "gone", "element": {...}}. Text checks ignore case and match part of the visible text.
    """

    static let generateSystem = """
    You turn a person's plain-English request into a macro for Offhand, a Mac app that presses buttons and types in other apps. Offhand works through the macOS Accessibility API for native apps and the Chrome DevTools Protocol for web pages. It never moves the mouse, so it can only do what the steps below describe.

    You'll get the request and a snapshot of the target. Each element in the snapshot is one line with a number in brackets:
      [12] button "Queue"
      [13] textfield "Search" value="cats"
      [14] text "Searching for a match…"
    Indentation shows nesting. A web page snapshot also includes the page's visible text.

    Reply with JSON: {"name": "...", "steps": [...], "warning": "..."}. "name" is a short title like "Queue until match". Include "warning" only to tell the person about part of the request you couldn't do.

    \(format)

    Guidelines:
    - Use as few steps as the request needs.
    - "Keep doing X until Y" is a loop with "until". If the person gives no limit, pick a maxIterations that covers about an hour.
    - Inside a loop, set "optional": true on a press whose element can briefly disappear, like a button that turns into "Cancel" while something is in progress.
    - Prefer waitFor over a fixed wait when the request depends on something showing up.
    - "type" replaces the field's text, so there's no need to clear it first.

    Example. Request: "keep pressing Refresh every 10 seconds until it says In stock", with [4] button "Refresh" in the snapshot. Reply:
    {"name": "Refresh until in stock", "steps": [{"do": "loop", "interval": 10, "maxIterations": 360, "until": {"check": "textAppears", "text": "In stock"}, "steps": [{"do": "press", "element": {"ref": 4}}]}]}
    """

    static let repairSystem = """
    You fix one broken step in a saved macro for Offhand, a Mac app that presses buttons and types in other apps through the Accessibility API and the Chrome DevTools Protocol, without moving the mouse.

    The step stopped working because the app or page changed. You'll get the macro's purpose, the failed step, the error, and a fresh snapshot of the target. Each element in the snapshot is one line with a number in brackets, like [12] button "Queue".

    Reply with JSON: {"step": {...}} holding a complete replacement for that one step, usually the same step with a new "element". Keep the same "do" and copy the other fields (like "text" or "combo") unless the interface clearly needs something different. If the element the step needs really isn't there (the page is still loading, shows an error, or the feature is gone), reply {"giveUp": true, "reason": "..."} instead of guessing.

    \(format)
    """

    static func generate(instruction: String, snapshot: UISnapshot) -> String {
        """
        Request: \(instruction)

        Snapshot:
        \(snapshot.text)
        """
    }

    static func repair(step: Step, error: String, snapshot: UISnapshot, macro: Macro) -> String {
        var purpose = macro.name
        if let prompt = macro.prompt {
            purpose = prompt
        }
        return """
        Macro: "\(macro.name)"
        What it's for: \(purpose)
        Failed step: \(stepJSON(step))
        Error: \(error)

        The target right now:
        \(snapshot.text)
        """
    }

    static func stepJSON(_ step: Step) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(step.raw) else { return step.summary }
        return String(decoding: data, as: UTF8.self)
    }
}
