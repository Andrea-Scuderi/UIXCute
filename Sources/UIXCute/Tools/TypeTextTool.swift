import Foundation

public struct TypeTextTool: UITool {
    public let definition = ToolDefinition(
        name: "typeText",
        description: "Type text into a text field or text view. Optionally clear the current content first.",
        inputSchema: [
            "type": "object",
            "properties": [
                "text": [
                    "type": "string",
                    "description": "The text to type."
                ],
                "identifier": [
                    "type": "string",
                    "description": "Accessibility identifier of the target field."
                ],
                "label": [
                    "type": "string",
                    "description": "Visible label or accessibility label of the target field."
                ],
                "clearFirst": [
                    "type": "boolean",
                    "description": "If true, clears existing text before typing. Defaults to false."
                ]
            ],
            "required": ["text"]
        ]
    )

    public init() {}

    public func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult {
        guard let text = input["text"] as? String else {
            throw UIXCuteError.malformedToolInput(tool: "typeText", detail: "'text' is required")
        }
        let identifier = input["identifier"] as? String
        let label = input["label"] as? String
        // Accept Bool or "true"/"false" string — small models occasionally emit the string form.
        let clearFirst: Bool
        if let b = input["clearFirst"] as? Bool {
            clearFirst = b
        } else if let s = input["clearFirst"] as? String {
            clearFirst = s.lowercased() == "true"
        } else {
            clearFirst = false
        }

        try await executor.typeText(text, identifier: identifier, label: label, clearFirst: clearFirst)
        return .success([.text("Typed '\(text)' into field (identifier=\(identifier ?? "-"), label=\(label ?? "-"))")])
    }
}
