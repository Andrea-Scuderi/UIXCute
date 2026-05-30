/// Parsed result of a single Bedrock Converse turn.
public struct AgentTurnResult: Sendable {
    /// Content blocks in the original order returned by Bedrock (text and tool_use blocks).
    public let content: [MessageContent]
    public let toolCalls: [ToolCall]
    public let stopReason: AgentStopReason
}
