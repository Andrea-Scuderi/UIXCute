/// Input/output token counts reported by the backend for a single converse turn.
/// `nil` means the backend did not report token counts.
public struct TokenUsage: Sendable {
    public let inputTokens: Int
    public let outputTokens: Int
}

/// Parsed result of a single LLM converse turn.
public struct AgentTurnResult: Sendable {
    /// Content blocks in the original order returned by the backend (text and tool_use blocks).
    public let content: [MessageContent]
    public let toolCalls: [ToolCall]
    public let stopReason: AgentStopReason
    /// Token counts for this turn, if the backend reported them.
    public let tokenUsage: TokenUsage?

    public init(
        content: [MessageContent],
        toolCalls: [ToolCall],
        stopReason: AgentStopReason,
        tokenUsage: TokenUsage? = nil
    ) {
        self.content = content
        self.toolCalls = toolCalls
        self.stopReason = stopReason
        self.tokenUsage = tokenUsage
    }
}
