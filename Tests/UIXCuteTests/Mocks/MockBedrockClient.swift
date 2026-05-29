import Foundation
@testable import UIXCute

/// A scripted Bedrock client that returns pre-configured responses without network calls.
final class MockBedrockAgentClient: @unchecked Sendable {
    struct ScriptedResponse {
        let toolCalls: [ToolCall]
        let text: String
        let stopReason: AgentStopReason

        static func toolUse(id: String = "t1", name: String, input: [String: Any] = [:]) -> ScriptedResponse {
            ScriptedResponse(
                toolCalls: [ToolCall(id: id, name: name, input: input)],
                text: "",
                stopReason: .toolUse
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

    func nextResponse() -> AgentTurnResult? {
        guard index < responses.count else { return nil }
        defer { index += 1 }
        let r = responses[index]
        return AgentTurnResult(
            text: r.text,
            toolCalls: r.toolCalls,
            stopReason: r.stopReason
        )
    }
}
