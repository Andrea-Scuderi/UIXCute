import Foundation

public struct GetContextTool: UITool {
    /// Stable tool name, referenced by `AgentLoop` to avoid double-capturing context.
    public static let toolName = "getContext"

    public let definition = ToolDefinition(
        name: GetContextTool.toolName,
        description: "Refresh and return the current UI state (accessibility tree and/or screenshot). Call this after any action to see the updated screen.",
        inputSchema: [
            "type": "object",
            "properties": [:]
        ]
    )

    private let perceptionMode: PerceptionMode

    public init(perceptionMode: PerceptionMode) {
        self.perceptionMode = perceptionMode
    }

    public func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult {
        let context = try await executor.captureContext(perceptionMode: perceptionMode)
        return .success(context.contentBlocks())
    }
}
