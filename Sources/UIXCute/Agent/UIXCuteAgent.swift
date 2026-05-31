#if canImport(XCTest)
import XCTest
import Foundation

/// The public entry point for agentic UI testing.
///
/// Import this class inside an Xcode UI test target.
///
/// **Autonomous mode** — describe the full goal; the agent plans and executes all steps:
/// ```swift
/// let report = try await UIXCuteAgent(app: app).run(goal: "Log in and verify the home screen.")
/// ```
///
/// **Step-by-step mode** — drive the agent one instruction at a time:
/// ```swift
/// let agent = UIXCuteAgent(app: app)
/// try await agent.step("Tap the Email field and type user@example.com")
/// try await agent.step("Tap Log In")
/// try await agent.assert("Home screen is visible")
/// ```
///
/// **Reading the execution report** — inspect every tool the agent invoked:
/// ```swift
/// do {
///     let report = try await agent.run(goal: "...")
///     print(report.steps)
/// } catch {
///     let report = await agent.lastExecutionReport  // partial trace on failure
///     print(report?.steps)
///     throw error
/// }
/// ```
///
/// - Note: UIXCuteAgent is an `actor` and is safe to use from async test functions.
public actor UIXCuteAgent {
    private let loop: AgentLoop

    /// Create an agent for the given application.
    /// - Parameters:
    ///   - app: The `XCUIApplication` under test (must already be launched or will be launched externally).
    ///   - configuration: Tuning parameters (model ID, timeouts, perception mode). Defaults to `.default`. Set `configuration.modelId` to override the `BEDROCK_MODEL_ID` environment variable.
    public init(app: XCUIApplication, configuration: UIXCuteConfiguration = .default) {
        let executor = XCUIActionExecutor(app: app, stepTimeout: configuration.stepTimeout)
        let client = BedrockAgentClient(modelId: configuration.modelId, region: configuration.region)
        self.loop = AgentLoop(client: client, executor: executor, configuration: configuration)
    }

    /// The execution report from the most recent `run`, `step`, or `assert` call.
    ///
    /// Always populated after a call completes — whether it succeeded or threw an error.
    /// Use this in a `catch` block to inspect the partial trace when the agent fails.
    public var lastExecutionReport: AgentExecutionReport? {
        get async { await loop.lastExecutionReport }
    }

    /// Run the agent autonomously until the goal is achieved or the configured limits are reached.
    ///
    /// Returns an `AgentExecutionReport` listing every tool the agent called, in order.
    ///
    /// - Parameter goal: A natural language description of what to accomplish and verify.
    /// - Returns: Full execution trace including all tool steps and outcome.
    /// - Throws: `UIXCuteError` on failure, timeout, or assertion mismatch.
    @discardableResult
    public func run(goal: String) async throws -> AgentExecutionReport {
        try await loop.run(goal: goal)
    }

    /// Execute one discrete natural language instruction.
    ///
    /// Returns an `AgentExecutionReport` for this instruction's execution trace.
    ///
    /// - Parameter instruction: A single action to perform, e.g. "Tap the Login button".
    /// - Returns: Execution trace for this step.
    /// - Throws: `UIXCuteError` if the instruction cannot be completed.
    @discardableResult
    public func step(_ instruction: String) async throws -> AgentExecutionReport {
        try await loop.step(instruction)
    }

    /// Verify that a condition is true in the current UI state.
    ///
    /// Returns an `AgentExecutionReport` describing how the assertion was evaluated.
    ///
    /// - Parameter condition: A natural language condition to check, e.g. "The title shows Welcome".
    /// - Returns: Execution trace for this assertion.
    /// - Throws: `UIXCuteError.assertionFailed` if the condition is not met.
    @discardableResult
    public func assert(_ condition: String) async throws -> AgentExecutionReport {
        try await loop.assert(condition)
    }
}
#endif
