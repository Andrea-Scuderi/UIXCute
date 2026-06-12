import Foundation

/// One tool invocation recorded during an agent run.
public struct ToolExecutionStep: @unchecked Sendable {
    public let stepIndex: Int
    public let toolName: String
    public let input: [String: Any]
    public let resultSummary: String
}

/// Full execution trace returned by every UIXCuteAgent method.
///
/// Returned on success. On failure the error is thrown (existing behavior),
/// and the partial trace remains accessible via `UIXCuteAgent.lastExecutionReport`.
public struct AgentExecutionReport: Sendable {
    public enum Outcome: Sendable {
        case success(reason: String)
        case failure(reason: String)
    }

    public let goal: String
    public let steps: [ToolExecutionStep]
    public let outcome: Outcome
    public let duration: TimeInterval
    /// Aggregate token counts across all converse turns in the run.
    /// `nil` when no backend in the run reported token usage (e.g. Bedrock before Phase 2).
    public let totalTokenUsage: TokenUsage?
}
