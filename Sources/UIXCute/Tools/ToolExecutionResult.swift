/// Result returned by a tool execution back to the agent loop.
public enum ToolExecutionResult: Sendable {
    /// The action completed; the content blocks are returned to the LLM as tool_result content.
    case success([MessageContent])
    /// The agent should terminate (the model called the terminate tool).
    case terminate(success: Bool, reason: String)
}
