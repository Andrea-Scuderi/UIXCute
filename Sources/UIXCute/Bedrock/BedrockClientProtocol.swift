public protocol BedrockClientProtocol: Sendable {
    func converse(
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition]
    ) async throws -> AgentTurnResult
}
