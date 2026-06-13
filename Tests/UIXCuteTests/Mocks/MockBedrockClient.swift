import Foundation
@testable import UIXCute

/// A scripted Bedrock client that returns pre-configured responses without network calls.
final class MockBedrockAgentClient: LLMClientProtocol, @unchecked Sendable {
    struct ScriptedResponse {
        let toolCalls: [ToolCall]
        let text: String
        let stopReason: AgentStopReason
        let tokenUsage: TokenUsage?

        init(toolCalls: [ToolCall], text: String, stopReason: AgentStopReason, tokenUsage: TokenUsage? = nil) {
            self.toolCalls = toolCalls
            self.text = text
            self.stopReason = stopReason
            self.tokenUsage = tokenUsage
        }

        static func toolUse(id: String = "t1", name: String, input: [String: Any] = [:], tokenUsage: TokenUsage? = nil) -> ScriptedResponse {
            ScriptedResponse(
                toolCalls: [ToolCall(id: id, name: name, input: input)],
                text: "",
                stopReason: .toolUse,
                tokenUsage: tokenUsage
            )
        }

        static func terminate(success: Bool, reason: String) -> ScriptedResponse {
            toolUse(
                name: "terminate",
                input: ["success": success, "reason": reason]
            )
        }

        static var endTurn: ScriptedResponse {
            ScriptedResponse(toolCalls: [], text: "Done.", stopReason: .endTurn)
        }
    }

    var responses: [ScriptedResponse] = []
    private var index = 0
    var callCount: Int { index }
    /// Messages received by each successive `converse` call, in order.
    var capturedMessages: [[ConversationMessage]] = []

    func converse(
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition]
    ) async throws -> AgentTurnResult {
        capturedMessages.append(messages)
        guard index < responses.count else {
            throw UIXCuteError.maxStepsExceeded(steps: responses.count)
        }
        defer { index += 1 }
        let r = responses[index]
        var content: [MessageContent] = []
        if !r.text.isEmpty { content.append(.text(r.text)) }
        for call in r.toolCalls {
            content.append(.toolUse(id: call.id, name: call.name, input: call.input))
        }
        return AgentTurnResult(
            content: content,
            toolCalls: r.toolCalls,
            stopReason: r.stopReason,
            tokenUsage: r.tokenUsage
        )
    }
}
