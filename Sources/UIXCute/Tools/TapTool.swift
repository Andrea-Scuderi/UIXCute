import Foundation

public struct TapTool: UITool {
    public let definition = ToolDefinition(
        name: "tap",
        description: "Tap a UI element. Provide at least one of identifier, label, or elementType to locate the element.",
        inputSchema: [
            "type": "object",
            "properties": [
                "identifier": [
                    "type": "string",
                    "description": "Accessibility identifier of the element (accessibilityIdentifier)."
                ],
                "label": [
                    "type": "string",
                    "description": "Visible label or accessibility label of the element."
                ],
                "elementType": [
                    "type": "string",
                    "description": "Element type hint, e.g. 'button', 'cell', 'link'."
                ]
            ]
        ]
    )

    public init() {}

    public func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult {
        let identifier = input["identifier"] as? String
        let label = input["label"] as? String
        let elementType = input["elementType"] as? String

        guard identifier != nil || label != nil || elementType != nil else {
            throw UIXCuteError.malformedToolInput(tool: "tap", detail: "provide at least one of identifier, label, or elementType")
        }

        try await executor.tap(identifier: identifier, label: label, elementType: elementType)
        return .success([.text("Tapped element (identifier=\(identifier ?? "-"), label=\(label ?? "-"))")])
    }
}
