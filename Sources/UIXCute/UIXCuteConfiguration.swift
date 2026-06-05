import Foundation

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
    /// When `true`, logs each LLM request/response and tool dispatch to the system log
    /// (subsystem "UIXCute", category "AgentLoop"). View with Console.app or
    /// `log stream --predicate 'subsystem == "UIXCute"' --level debug`.
    public var enableLogging: Bool
    /// When non-nil, each `converse()` call appends one JSONL record to this file on the
    /// Mac filesystem (the XCUITest runner process is not sandboxed). The file and any
    /// intermediate directories are created automatically. Use this to capture raw
    /// request/response pairs for prompt engineering.
    public var logFileURL: URL?

    public init(
        modelId: String? = nil,
        region: String? = nil,
        maxSteps: Int = 40,
        stepTimeout: TimeInterval = 15,
        totalTimeout: TimeInterval = 180,
        perceptionMode: PerceptionMode = .accessibilityTree,
        enableLogging: Bool = false,
        logFileURL: URL? = nil
    ) {
        self.modelId = modelId
        self.region = region
        self.maxSteps = maxSteps
        self.stepTimeout = stepTimeout
        self.totalTimeout = totalTimeout
        self.perceptionMode = perceptionMode
        self.enableLogging = enableLogging
        self.logFileURL = logFileURL
    }

    public static let `default` = UIXCuteConfiguration()
}
