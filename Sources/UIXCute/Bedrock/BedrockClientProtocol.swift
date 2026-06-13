public protocol LLMClientProtocol: Sendable {
    func converse(
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition]
    ) async throws -> AgentTurnResult
}

@available(*, deprecated, renamed: "LLMClientProtocol")
public typealias BedrockClientProtocol = LLMClientProtocol
