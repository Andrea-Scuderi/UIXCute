import Foundation

/// Controls how the agent perceives the current UI state.
public enum PerceptionMode: Sendable {
    /// Only the XCUIApplication accessibility hierarchy (lower token cost).
    case accessibilityTree
    /// Only a base64-encoded PNG screenshot.
    case screenshotOnly
    /// Both accessibility tree and screenshot (highest fidelity, highest cost).
    case screenshotAndAccessibilityTree
    /// Accessibility tree when available; screenshot only when the tree is empty.
    /// Balances cost and fidelity for apps with custom or canvas-rendered views.
    case screenshotFallback
}

public struct UIXCuteConfiguration: Sendable {
    /// Bedrock model ID override. `nil` defers to the `BEDROCK_MODEL_ID` environment variable.
    public var modelId: String?
    /// AWS region override. `nil` defers to the `AWS_REGION` environment variable.
    public var region: String?
    /// Maximum number of LLM↔tool round-trips before the agent gives up.
    public var maxSteps: Int
    /// Per-action timeout passed to `waitForElement` and XCUI interactions.
    public var stepTimeout: TimeInterval
    /// Wall-clock budget for the entire `run(goal:)` or `step(_:)` call.
    public var totalTimeout: TimeInterval
    /// Controls what UI state snapshot is sent to the model each turn.
    public var perceptionMode: PerceptionMode

    public init(
        modelId: String? = nil,
        region: String? = nil,
        maxSteps: Int = 40,
        stepTimeout: TimeInterval = 15,
        totalTimeout: TimeInterval = 180,
        perceptionMode: PerceptionMode = .accessibilityTree
    ) {
        self.modelId = modelId
        self.region = region
        self.maxSteps = maxSteps
        self.stepTimeout = stepTimeout
        self.totalTimeout = totalTimeout
        self.perceptionMode = perceptionMode
    }

    public static let `default` = UIXCuteConfiguration()
}
