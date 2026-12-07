import Foundation

/// JSON schemas for LLM replies. Every object closes with additionalProperties: false,
/// which Claude's structured outputs require and other providers accept.
enum MacroSchema {
    static let string: [String: Any] = ["type": "string"]
    static let number: [String: Any] = ["type": "number"]

    static let element: [String: Any] = [
        "type": "object",
        "description": "Use {\"ref\": N} for an element in the snapshot. Otherwise describe it with role and title.",
        "properties": [
            "ref": ["type": "integer", "description": "The element's number in the snapshot."],
            "role": ["type": "string", "description": "Like button, textfield, link, checkbox."],
            "title": ["type": "string", "description": "Its visible label or text."],
            "selector": ["type": "string", "description": "CSS selector, web pages only."],
            "id": ["type": "string"],
        ],
        "additionalProperties": false,
    ]

    static let condition: [String: Any] = [
        "type": "object",
        "properties": [
            "check": ["type": "string", "enum": ["exists", "gone", "textAppears", "textGone"]],
            "element": element,
            "text": string,
        ],
        "required": ["check"],
        "additionalProperties": false,
    ]

    /// Loops may only hold plain steps, which also keeps the schema non-recursive.
    static func step(allowLoop: Bool) -> [String: Any] {
        var actions = ["press", "type", "focus", "key", "wait", "waitFor", "stop"]
        var properties: [String: Any] = [
            "element": element,
            "text": ["type": "string", "description": "What to type."],
            "combo": ["type": "string", "description": "Like return, escape, tab, cmd+s."],
            "seconds": number,
            "condition": condition,
            "timeout": number,
            "optional": ["type": "boolean", "description": "Skip quietly if the element isn't there."],
        ]
        if allowLoop {
            actions.append("loop")
            properties["steps"] = ["type": "array", "items": step(allowLoop: false)]
            properties["until"] = condition
            properties["interval"] = number
            properties["maxIterations"] = ["type": "integer"]
        }
        properties["do"] = ["type": "string", "enum": actions]
        return [
            "type": "object",
            "properties": properties,
            "required": ["do"],
            "additionalProperties": false,
        ]
    }

    static let macro: [String: Any] = [
        "type": "object",
        "properties": [
            "name": ["type": "string", "description": "A short title for the macro."],
            "steps": ["type": "array", "items": step(allowLoop: true)],
            "warning": ["type": "string", "description": "Only if part of the request can't be done."],
        ],
        "required": ["name", "steps"],
        "additionalProperties": false,
    ]

    static let repair: [String: Any] = [
        "type": "object",
        "properties": [
            "step": step(allowLoop: false),
            "giveUp": ["type": "boolean"],
            "reason": string,
        ],
        "additionalProperties": false,
    ]

    static func text(_ schema: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
