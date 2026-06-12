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
    /// Maximum time to wait for the UI to stop changing before capturing context.
    /// XCUITest's automatic idle synchronization already waits for the main run loop to quiesce
    /// on each snapshot; this adds a short stability check on top to let animations (navigation
    /// pushes, sheet presentations) finish before the model observes the screen. The wait exits
    /// as soon as two consecutive snapshots match, so a static screen pays only one poll interval.
    /// Set to `0` to disable and rely solely on XCUITest's idle synchronization.
    public var captureSettleTimeout: TimeInterval
    /// Wall-clock budget for the entire `run(goal:)` or `step(_:)` call.
    public var totalTimeout: TimeInterval
    /// Controls what UI state snapshot is sent to the model each turn.
    public var perceptionMode: PerceptionMode
    /// When non-nil, screenshots are downscaled so their longer edge is at most this many pixels
    /// before being sent to the model. Full-resolution Retina PNGs are large and slow, and vision
    /// models downsample internally anyway (gemma ≈ 896px), so this cuts token cost and latency
    /// with little accuracy loss. Only affects perception modes that capture a screenshot.
    /// Set to `nil` to send full-resolution screenshots.
    public var screenshotMaxDimension: Int?
    /// Maximum number of consecutive failed tool actions (element-not-found errors converted to
    /// corrective messages) before the loop gives up and throws. Prevents a confused model from
    /// looping indefinitely on a hallucinated element. Set to `0` to disable the guard.
    public var maxConsecutiveToolFailures: Int
    /// When non-nil, the accessibility tree sent to the model is truncated to this many lines.
    /// Lines beyond the limit are replaced with a trailing "… N more lines" marker.
    /// Recommended value for small models: ~300. `nil` = no limit (default).
    public var maxAccessibilityTreeLines: Int?
    /// When non-nil, the conversation history passed to `converse()` is capped to this many
    /// assistant↔tool-result message pairs, always keeping the first (goal) message.
    /// Older middle messages are replaced with a single placeholder to stay within `num_ctx`.
    /// `nil` = no limit (default).
    public var maxHistoryMessagePairs: Int?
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
        captureSettleTimeout: TimeInterval = 1.0,
        perceptionMode: PerceptionMode = .accessibilityTree,
        screenshotMaxDimension: Int? = 1024,
        maxConsecutiveToolFailures: Int = 3,
        maxAccessibilityTreeLines: Int? = nil,
        maxHistoryMessagePairs: Int? = nil,
        enableLogging: Bool = false,
        logFileURL: URL? = nil
    ) {
        self.modelId = modelId
        self.region = region
        self.maxSteps = maxSteps
        self.stepTimeout = stepTimeout
        self.totalTimeout = totalTimeout
        self.captureSettleTimeout = captureSettleTimeout
        self.perceptionMode = perceptionMode
        self.screenshotMaxDimension = screenshotMaxDimension
        self.maxConsecutiveToolFailures = maxConsecutiveToolFailures
        self.maxAccessibilityTreeLines = maxAccessibilityTreeLines
        self.maxHistoryMessagePairs = maxHistoryMessagePairs
        self.enableLogging = enableLogging
        self.logFileURL = logFileURL
    }

    public static let `default` = UIXCuteConfiguration()
}
