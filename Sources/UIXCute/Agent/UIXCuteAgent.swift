#if canImport(XCTest)
import XCTest
import Foundation

/// The public entry point for agentic UI testing.
///
/// Import this class inside an Xcode UI test target.
///
/// **Autonomous mode** — describe the full goal; the agent plans and executes all steps:
/// ```swift
/// try await UIXCuteAgent(app: app).run(goal: "Log in and verify the home screen.")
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

    /// Run the agent autonomously until the goal is achieved or the configured limits are reached.
    ///
    /// The agent captures the initial UI state, sends it to Bedrock, and iterates through tool
    /// calls until it calls `terminate(success: true)`.
    ///
    /// - Parameter goal: A natural language description of what to accomplish and verify.
    /// - Throws: `UIXCuteError` on failure, timeout, or assertion mismatch.
    public func run(goal: String) async throws {
        try await loop.run(goal: goal)
    }

    /// Execute one discrete natural language instruction.
    ///
    /// Suitable for step-by-step tests where each action is explicit.
    ///
    /// - Parameter instruction: A single action to perform, e.g. "Tap the Login button".
    /// - Throws: `UIXCuteError` if the instruction cannot be completed.
    public func step(_ instruction: String) async throws {
        try await loop.step(instruction)
    }

    /// Verify that a condition is true in the current UI state.
    ///
    /// The agent evaluates the condition against the live accessibility tree (and optional screenshot),
    /// then calls `terminate`. If the condition is not met, throws `UIXCuteError.assertionFailed`.
    ///
    /// - Parameter condition: A natural language condition to check, e.g. "The title shows Welcome".
    /// - Throws: `UIXCuteError.assertionFailed` if the condition is not met.
    public func assert(_ condition: String) async throws {
        try await loop.assert(condition)
    }
}
#endif
