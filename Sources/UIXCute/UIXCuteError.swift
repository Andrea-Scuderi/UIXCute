import Foundation

public enum UIXCuteError: Error, Sendable {
    /// The agent reached the configured `maxSteps` limit without terminating.
    case maxStepsExceeded(steps: Int)
    /// The call exceeded `totalTimeout`.
    case timeout(TimeInterval)
    /// A Bedrock API call failed.
    case bedrockError(underlying: any Error)
    /// An LLM backend call failed (e.g. Ollama or future backends).
    case llmError(underlying: any Error)
    /// An XCUIAutomation action failed.
    case xcuiError(underlying: any Error)
    /// An `assert(_:)` condition evaluated to false by the model.
    case assertionFailed(reason: String)
    /// The agent called `terminate(success: false, reason:)`.
    case agentTerminatedWithFailure(reason: String)
    /// A required parameter was missing from a tool call payload.
    case malformedToolInput(tool: String, detail: String)
    /// The agent produced N consecutive failed actions (element-not-found), hitting the configured limit.
    case consecutiveToolFailuresExceeded(count: Int)
}

extension UIXCuteError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .maxStepsExceeded(let n):
            return "UIXCute: agent exceeded \(n) steps without completing the goal."
        case .timeout(let t):
            return "UIXCute: timed out after \(t) seconds."
        case .bedrockError(let err):
            return "UIXCute: Bedrock error — \(err.localizedDescription)"
        case .llmError(let err):
            return "UIXCute: LLM backend error — \(err.localizedDescription)"
        case .xcuiError(let err):
            return "UIXCute: XCUIAutomation error — \(err.localizedDescription)"
        case .assertionFailed(let reason):
            return "UIXCute assertion failed: \(reason)"
        case .agentTerminatedWithFailure(let reason):
            return "UIXCute: agent reported failure — \(reason)"
        case .malformedToolInput(let tool, let detail):
            return "UIXCute: malformed input for tool '\(tool)' — \(detail)"
        case .consecutiveToolFailuresExceeded(let count):
            return "UIXCute: agent produced \(count) consecutive failed actions — giving up."
        }
    }
}
