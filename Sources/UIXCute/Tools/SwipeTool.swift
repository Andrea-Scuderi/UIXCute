import Foundation

public struct SwipeTool: UITool {
    public let definition = ToolDefinition(
        name: "swipe",
        description: "Perform a swipe gesture on an element or the whole screen.",
        inputSchema: [
            "type": "object",
            "properties": [
                "direction": [
                    "type": "string",
                    "enum": ["up", "down", "left", "right"],
                    "description": "Direction of the swipe."
                ],
                "identifier": [
                    "type": "string",
                    "description": "Accessibility identifier of the target element. Omit to swipe the whole screen."
                ]
            ],
            "required": ["direction"]
        ]
    )

    public init() {}

    public func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult {
        guard let dirStr = input["direction"] as? String,
              let direction = SwipeDirection(rawValue: dirStr) else {
            throw UIXCuteError.malformedToolInput(tool: "swipe", detail: "'direction' must be one of: up, down, left, right")
        }
        let identifier = input["identifier"] as? String
        try await executor.swipe(direction: direction, identifier: identifier)
        return .success([.text("Swiped \(dirStr) on \(identifier ?? "screen")")])
    }
}
