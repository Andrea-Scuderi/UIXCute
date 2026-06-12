#if canImport(XCTest)
import XCTest
import Foundation
import os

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
/// **Selecting a backend** — use a local Ollama model instead of Bedrock:
/// ```swift
/// let agent = UIXCuteAgent(app: app, backend: .ollama(model: "llama3.2"))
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
    private let loop: any AgentLoopProtocol

    /// Create an agent for the given application using the default Bedrock backend.
    /// - Parameters:
    ///   - app: The `XCUIApplication` under test.
    ///   - configuration: Tuning parameters (model ID, timeouts, perception mode). Defaults to `.default`.
    public init(app: XCUIApplication, configuration: UIXCuteConfiguration = .default) {
        self.init(app: app, configuration: configuration, backend: .bedrock)
    }

    /// Create an agent for the given application with an explicit backend selection.
    /// - Parameters:
    ///   - app: The `XCUIApplication` under test.
    ///   - configuration: Tuning parameters (timeouts, perception mode). Defaults to `.default`.
    ///   - backend: The LLM backend to use. Use `.ollama(model:)` for a local model.
    public init(app: XCUIApplication, configuration: UIXCuteConfiguration = .default, backend: AgentBackend) {
        let executor = XCUIActionExecutor(
            app: app,
            stepTimeout: configuration.stepTimeout,
            settleTimeout: configuration.captureSettleTimeout,
            screenshotMaxDimension: configuration.screenshotMaxDimension
        )
        let client: any LLMClientProtocol
        switch backend {
        case .bedrock:
            client = BedrockAgentClient(modelId: configuration.modelId, region: configuration.region)
        case .ollama(let baseURL, let model, let options):
            client = OllamaAgentClient(baseURL: baseURL, model: model, options: options)
        }
        let effectiveClient: any LLMClientProtocol
        if let url = configuration.logFileURL {
            do {
                effectiveClient = try LoggingLLMClient(wrapping: client, logFileURL: url)
            } catch {
                Logger(subsystem: "UIXCute", category: "AgentLoop")
                    .warning("LoggingLLMClient init failed (\(error.localizedDescription, privacy: .public)); logging disabled")
                effectiveClient = client
            }
        } else {
            effectiveClient = client
        }
        self.loop = AgentLoop(client: effectiveClient, executor: executor, configuration: configuration)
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

    /// Execute one discrete natural language instruction with an explicit success criterion.
    ///
    /// Use this when the default success heuristic is ambiguous — for example when tapping a
    /// button navigates away (so the button disappears) or when the post-action screen name
    /// differs from what a small local model might assume.
    ///
    /// ```swift
    /// try await agent.step("Tap Sign Out", expecting: "The login screen is visible")
    /// try await agent.step(#"Log in with user@example.com / password123"#,
    ///                       expecting: "The Products screen is visible")
    /// ```
    ///
    /// - Parameters:
    ///   - instruction: A single action to perform.
    ///   - expecting: A natural language description of the expected post-action state.
    ///                The model uses this as the sole success criterion.
    /// - Returns: Execution trace for this step.
    /// - Throws: `UIXCuteError` if the instruction cannot be completed.
    @discardableResult
    public func step(_ instruction: String, expecting successCriterion: String) async throws -> AgentExecutionReport {
        if let agentLoop = loop as? AgentLoop {
            return try await agentLoop.step(instruction, expecting: successCriterion)
        }
        // Fallback for custom AgentLoopProtocol implementations: append the criterion inline.
        return try await loop.step("\(instruction)\nExpected result: \(successCriterion)")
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
