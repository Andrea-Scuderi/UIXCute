import Foundation

public struct TerminateTool: UITool {
    public let definition = ToolDefinition(
        name: "terminate",
        description: "End the test. Call with success=true when the goal is achieved, or success=false when it cannot be completed.",
        inputSchema: [
            "type": "object",
            "properties": [
                "success": [
                    "type": "boolean",
                    "description": "true if the test goal was met, false if it failed."
                ],
                "reason": [
                    "type": "string",
                    "description": "Human-readable explanation of the outcome."
                ]
            ],
            "required": ["success", "reason"]
        ]
    )

    public init() {}

    public func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult {
        guard let success = input["success"] as? Bool else {
            throw UIXCuteError.malformedToolInput(tool: "terminate", detail: "'success' (Bool) is required")
        }
        let reason = (input["reason"] as? String) ?? "(no reason provided)"
        return .terminate(success: success, reason: reason)
    }
}
