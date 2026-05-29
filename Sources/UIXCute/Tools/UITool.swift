import Foundation

/// Result returned by a tool execution back to the agent loop.
public enum ToolExecutionResult: Sendable {
    /// The action completed; the content blocks are returned to the LLM as tool_result content.
    case success([MessageContent])
    /// The agent should terminate (the model called the terminate tool).
    case terminate(success: Bool, reason: String)
}

/// Abstract description of a tool exposed to the Bedrock model.
/// Marked @unchecked Sendable because inputSchema is a compile-time literal dict that is never mutated.
public struct ToolDefinition: @unchecked Sendable {
    public let name: String
    public let description: String
    /// JSON Schema object describing the tool's input parameters.
    public let inputSchema: [String: Any]

    public init(name: String, description: String, inputSchema: [String: Any]) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }
}

/// A single tool that the LLM can invoke.
public protocol UITool: Sendable {
    var definition: ToolDefinition { get }
    func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult
}
