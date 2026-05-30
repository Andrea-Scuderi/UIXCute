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

Entering text:
- To fill a `TextField` or `SecureTextField`, ALWAYS use `typeText` — never `tap`.
  Pass the field's `identifier` (preferred) or `label` plus the `text` to type.
  Example: typeText(identifier: "email_field", text: "user@example.com")
  Example: typeText(identifier: "password_field", text: "secret123")
- Use `tap` only for Buttons, Cells, Tabs, and other non-text interactive elements.

Accessibility tree format:
  Each line shows: Element type, identifier (if any), label (if any), value (if any).
  Examples:
    Button,          id="login_button",   label="Sign In"
    TextField,       id="email_field",    placeholderValue="Email"
    SecureTextField, id="password_field", placeholderValue="Password"
"""

/// Core agentic loop — drives the conversation with Bedrock and dispatches tool calls.
/// Does not depend on XCTest; the executor is injected via protocol.
actor AgentLoop {
    private let client: any BedrockClientProtocol
    private let executor: any ActionExecutorProtocol
    private let tools: [String: any UITool]
    private let configuration: UIXCuteConfiguration
    private var history: [ConversationMessage] = []

    init(
        client: any BedrockClientProtocol,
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
            content: userContent(header: "Goal: \(goal)\n\nCurrent UI state:", context: context)
        )
        history = [userMessage]
        try await loop()
    }

    /// Execute a single user instruction (step-by-step mode).
    func step(_ instruction: String) async throws {
        let context = try await executor.captureContext(perceptionMode: configuration.perceptionMode)
        let userMessage = ConversationMessage(
            role: .user,
            content: userContent(header: "Instruction: \(instruction)\n\nCurrent UI state:", context: context)
        )
        history.append(userMessage)
        try await loop()
    }

    /// Evaluate a boolean assertion against the current UI state.
    func assert(_ condition: String) async throws {
        let context = try await executor.captureContext(perceptionMode: configuration.perceptionMode)
        let header = """
            Assert the following condition is true. \
            Call terminate(success: true) if it holds, or terminate(success: false, reason: <why it failed>) if it does not.
            Condition: \(condition)

            Current UI state:
            """
        let userMessage = ConversationMessage(
            role: .user,
            content: userContent(header: header, context: context)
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
                messages: historyDroppingStaleScreenshots(),
                tools: tools.values.map { $0.definition }
            )

            // Append assistant turn to history using the original block order from Bedrock.
            history.append(ConversationMessage(role: .assistant, content: response.content))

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
                    let summary = success ? "Test terminated successfully." : "Test terminated: \(reason)"
                    toolResultContents.append(.toolResult(id: call.id, content: [.text(summary)], isError: !success))
                    history.append(ConversationMessage(role: .user, content: toolResultContents))
                    if success {
                        return
                    } else {
                        throw UIXCuteError.agentTerminatedWithFailure(reason: reason)
                    }
                case .success(let contents):
                    toolResultContents.append(.toolResult(id: call.id, content: contents, isError: false))
                }
            }

            if !toolResultContents.isEmpty {
                history.append(ConversationMessage(role: .user, content: toolResultContents))
            }

            steps += 1
        }

        throw UIXCuteError.maxStepsExceeded(steps: configuration.maxSteps)
    }

    private func userContent(header: String, context: UIContext) -> [MessageContent] {
        var textParts: [String] = [header]
        if let tree = context.accessibilityTree {
            textParts.append("## Accessibility Tree\n\(tree)")
        } else if context.screenshotBase64 == nil {
            textParts.append("(no UI context available)")
        }
        var blocks: [MessageContent] = [.text(textParts.joined(separator: "\n\n"))]
        if let b64 = context.screenshotBase64 {
            blocks.append(.image(base64: b64))
        }
        return blocks
    }

    private func historyDroppingStaleScreenshots() -> [ConversationMessage] {
        droppingStaleScreenshots(from: history)
    }

    private func executeToolCall(_ call: ToolCall) async throws -> ToolExecutionResult {
        guard let tool = tools[call.name] else {
            return .success([.text("Unknown tool '\(call.name)' — skipping.")])
        }
        do {
            return try await tool.execute(input: call.input, executor: executor)
        } catch let error as UIXCuteError {
            throw error
        } catch {
            return .success([.text("Tool '\(call.name)' error: \(error.localizedDescription)")])
        }
    }
}

// MARK: - Screenshot history trimming (free functions for testability)

/// Returns `history` with all but the most recent `.image` block replaced by a text placeholder.
/// Scans both top-level content blocks and blocks nested inside `.toolResult` entries.
func droppingStaleScreenshots(from history: [ConversationMessage]) -> [ConversationMessage] {
    let total = history.flatMap(\.content).reduce(0) { $0 + imageBlockCount(in: $1) }
    guard total > 1 else { return history }
    let toReplace = total - 1
    var replaced = 0
    return history.map { message in
        ConversationMessage(
            role: message.role,
            content: message.content.map { replacingStaleImage(in: $0, toReplace: toReplace, replaced: &replaced) }
        )
    }
}

private func imageBlockCount(in block: MessageContent) -> Int {
    switch block {
    case .image:                          return 1
    case .toolResult(_, let nested, _):  return nested.reduce(0) { $0 + imageBlockCount(in: $1) }
    default:                              return 0
    }
}

private func replacingStaleImage(in block: MessageContent, toReplace: Int, replaced: inout Int) -> MessageContent {
    switch block {
    case .image:
        guard replaced < toReplace else { return block }
        replaced += 1
        return .text("[screenshot replaced by latest]")
    case .toolResult(let id, let nested, let isError):
        return .toolResult(
            id: id,
            content: nested.map { replacingStaleImage(in: $0, toReplace: toReplace, replaced: &replaced) },
            isError: isError
        )
    default:
        return block
    }
}
