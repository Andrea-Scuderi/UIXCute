import Foundation

/// System prompt injected at the start of every conversation.
private let systemPrompt = """
You are an expert iOS QA engineer performing automated UI testing using XCUIAutomation.
Your job is to interact with an iOS app and complete the test goal described by the user.

Guidelines:
- Use the accessibility tree to find elements by their `identifier` or `label`.
- After each interaction, call `getContext` to observe the updated UI state.
- If an element is not visible, try scrolling to reveal it before giving up.
- When the goal is fully achieved, call `terminate` with `success: true`.
- If the goal cannot be achieved after exhausting reasonable attempts, call `terminate` with `success: false` and a clear reason.
- For assertion tasks: evaluate the condition against the current UI context and call `terminate` immediately.

Accessibility tree format:
  Each line shows: Element type, identifier (if any), label (if any), value (if any).
  Example: Button, id="login_button", label="Log In"
"""

/// Core agentic loop — drives the conversation with Bedrock and dispatches tool calls.
/// Does not depend on XCTest; the executor is injected via protocol.
actor AgentLoop {
    private let client: BedrockAgentClient
    private let executor: any ActionExecutorProtocol
    private let tools: [String: any UITool]
    private let configuration: UIXCuteConfiguration
    private var history: [ConversationMessage] = []

    init(
        client: BedrockAgentClient,
        executor: any ActionExecutorProtocol,
        configuration: UIXCuteConfiguration
    ) {
        self.client = client
        self.executor = executor
        self.configuration = configuration

        let waitTool = WaitForElementTool(defaultTimeout: configuration.stepTimeout)
        let getCtxTool = GetContextTool(perceptionMode: configuration.perceptionMode)
        let allTools: [any UITool] = [
            TapTool(),
            TypeTextTool(),
            SwipeTool(),
            ScrollTool(),
            waitTool,
            getCtxTool,
            TerminateTool(),
        ]
        self.tools = Dictionary(uniqueKeysWithValues: allTools.map { ($0.definition.name, $0) })
    }

    /// Run autonomously until the agent calls `terminate` or limits are hit.
    func run(goal: String) async throws {
        let context = try await executor.captureContext(perceptionMode: configuration.perceptionMode)
        let userMessage = ConversationMessage(
            role: .user,
            content: [.text("Goal: \(goal)\n\nCurrent UI state:\n\(context.textDescription())")]
        )
        history = [userMessage]
        try await loop()
    }

    /// Execute a single user instruction (step-by-step mode).
    func step(_ instruction: String) async throws {
        let context = try await executor.captureContext(perceptionMode: configuration.perceptionMode)
        let userMessage = ConversationMessage(
            role: .user,
            content: [.text("Instruction: \(instruction)\n\nCurrent UI state:\n\(context.textDescription())")]
        )
        history.append(userMessage)
        try await loop()
    }

    /// Evaluate a boolean assertion against the current UI state.
    func assert(_ condition: String) async throws {
        let context = try await executor.captureContext(perceptionMode: configuration.perceptionMode)
        let userMessage = ConversationMessage(
            role: .user,
            content: [.text("""
            Assert the following condition is true. \
            Call terminate(success: true) if it holds, or terminate(success: false, reason: <why it failed>) if it does not.
            Condition: \(condition)

            Current UI state:
            \(context.textDescription())
            """)]
        )
        history.append(userMessage)
        try await loop()
    }

    // MARK: - Private

    private func loop() async throws {
        let deadline = Date().addingTimeInterval(configuration.totalTimeout)
        var steps = 0

        while steps < configuration.maxSteps {
            if Date() > deadline {
                throw UIXCuteError.timeout(configuration.totalTimeout)
            }

            let response: AgentTurnResult = try await client.converse(
                system: systemPrompt,
                messages: history,
                tools: tools.values.map { $0.definition }
            )

            // Append assistant turn to history
            let assistantMessage = ConversationMessage(
                role: .assistant,
                content: response.toolCalls.map { call in
                    .toolUse(id: call.id, name: call.name, input: call.input)
                } + (response.text.isEmpty ? [] : [.text(response.text)])
            )
            history.append(assistantMessage)

            if response.stopReason == .endTurn && response.toolCalls.isEmpty {
                // Model finished without calling terminate — treat as implicit success
                return
            }

            // Execute each tool call and collect results
            var toolResultContents: [MessageContent] = []
            for call in response.toolCalls {
                let result = try await executeToolCall(call)
                switch result {
                case .terminate(let success, let reason):
                    if success {
                        return
                    } else {
                        throw UIXCuteError.agentTerminatedWithFailure(reason: reason)
                    }
                case .success(let text):
                    toolResultContents.append(.toolResult(id: call.id, content: text, isError: false))
                }
            }

            if !toolResultContents.isEmpty {
                history.append(ConversationMessage(role: .user, content: toolResultContents))
            }

            steps += 1
        }

        throw UIXCuteError.maxStepsExceeded(steps: configuration.maxSteps)
    }

    private func executeToolCall(_ call: ToolCall) async throws -> ToolExecutionResult {
        guard let tool = tools[call.name] else {
            return .success("Unknown tool '\(call.name)' — skipping.")
        }
        do {
            return try await tool.execute(input: call.input, executor: executor)
        } catch let error as UIXCuteError {
            throw error
        } catch {
            return .success("Tool '\(call.name)' error: \(error.localizedDescription)")
        }
    }
}
