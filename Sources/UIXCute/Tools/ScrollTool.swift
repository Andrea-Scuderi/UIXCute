import Foundation

public struct ScrollTool: UITool {
    public let definition = ToolDefinition(
        name: "scroll",
        description: "Scroll inside a scrollable element (table, collection, scroll view).",
        inputSchema: [
            "type": "object",
            "properties": [
                "direction": [
                    "type": "string",
                    "enum": ["up", "down", "left", "right"],
                    "description": "Scroll direction."
                ],
                "identifier": [
                    "type": "string",
                    "description": "Accessibility identifier of the scrollable container. Omit to scroll the first scrollable element."
                ]
            ],
            "required": ["direction"]
        ]
    )

    public init() {}

    public func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult {
        guard let dirStr = input["direction"] as? String,
              let direction = ScrollDirection(rawValue: dirStr) else {
            throw UIXCuteError.malformedToolInput(tool: "scroll", detail: "'direction' must be one of: up, down, left, right")
        }
        let identifier = input["identifier"] as? String
        try await executor.scroll(direction: direction, identifier: identifier)
        return .success([.text("Scrolled \(dirStr) in \(identifier ?? "default scroll view")")])
    }
}
