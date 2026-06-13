import Foundation
import os

/// System prompt injected at the start of every conversation.
let systemPrompt = """
You are an expert iOS QA engineer performing automated UI testing using XCUIAutomation.
Your job is to interact with an iOS app and complete the test goal described by the user.

Guidelines:
- Use the accessibility tree to find elements by their `identifier` or `label`.
- After every action, the updated UI state is returned to you automatically — read it before deciding your next step. You do not need to request it.
- If an element is not visible, use `scroll` to reveal it before giving up.
- If a dialog, sheet, alert, or popup that is not part of your goal covers the screen
  (permission prompts, "What's New", rating requests, onboarding), dismiss it first — tap
  its Close, OK, Continue, Not Now, Allow, Dismiss, or "✕" control — then resume the goal.
  Such a dialog appearing right after an action usually means that action SUCCEEDED, so do
  not report failure just because the expected screen is temporarily hidden behind it.
- When a `## System Alert (SpringBoard)` section appears in the UI state, an iOS system
  permission alert is on screen. ONLY the buttons listed in that section are tappable — tap
  the appropriate one by its `label` (e.g. "Allow Once", "Allow While Using App") to proceed,
  and ignore the app elements above it until the alert is gone.
- When the goal is fully achieved, call `terminate` with `success: true`.
- If the goal cannot be achieved after exhausting reasonable attempts, call `terminate` with `success: false` and a clear reason.
- For assertion tasks: evaluate the condition against the current UI context and call `terminate` immediately.
- NEVER repeat an action you have already performed successfully.

Judging success:
- When you tap a navigating control (Sign In, Log Out, Submit, Confirm, Back), that button
  will DISAPPEAR from the next UI state — this is normal and means the action SUCCEEDED.
  Never call terminate(success: false) just because an element you just tapped is no longer
  visible; instead read what screen appeared and judge against the goal.
- Judge success against the LITERAL goal text. Do not invent screen names or flows that the
  goal did not mention. For example: if the goal says "log in", any post-login screen
  (product list, dashboard, home) counts as success — do not demand a specific screen name.
- If an explicit "Expected result" is provided with the instruction, use that as the sole
  success criterion; ignore your own assumptions about what the screen should look like.

Entering text:
- To fill a `TextField` or `SecureTextField`, ALWAYS use `typeText` — never `tap`.
  Pass the field's `identifier` (preferred) or `label` plus the `text` to type.
- Use `tap` only for Buttons, Cells, Tabs, and other non-text interactive elements.
"""

/// Core agentic loop — drives the conversation with Bedrock and dispatches tool calls.
/// Does not depend on XCTest; the executor is injected via protocol.
actor AgentLoop: AgentLoopProtocol {
    private let client: any LLMClientProtocol
    private let executor: any ActionExecutorProtocol
    private let tools: [String: any UITool]
    private let configuration: UIXCuteConfiguration
    private let logger = Logger(subsystem: "UIXCute", category: "AgentLoop")
    private var history: [ConversationMessage] = []

    private var executionSteps: [ToolExecutionStep] = []
    private var stepCounter: Int = 0
    private var runStartTime: Date = Date()
    private var totalInputTokens: Int = 0
    private var totalOutputTokens: Int = 0
    private var consecutiveToolFailures: Int = 0
    /// Set by `executeToolCall` to signal whether the most recent call converted a `xcuiError`
    /// into a corrective tool result rather than performing a real action.
    private var lastToolCallWasFailure: Bool = false
    /// Key of the last *real* (non-error) successful tool call, used for repeated-action detection.
    private var lastSuccessfulCallKey: String? = nil
    private(set) var lastExecutionReport: AgentExecutionReport?

    init(
        client: any LLMClientProtocol,
        executor: any ActionExecutorProtocol,
        configuration: UIXCuteConfiguration
    ) {
        self.client = client
        self.executor = executor
        self.configuration = configuration

        // `getContext` is intentionally not registered: fresh UI state is auto-appended to every
        // action's tool result (see `freshContextBlocks`), so the model never needs to ask for it.
        // `swipe`/`scroll` are merged into the single `scroll` tool to reduce wrong-tool selection.
        let waitTool = WaitForElementTool(defaultTimeout: configuration.stepTimeout)
        let allTools: [any UITool] = [
            TapTool(),
            TypeTextTool(),
            ScrollTool(),
            waitTool,
            TerminateTool(),
        ]
        self.tools = Dictionary(uniqueKeysWithValues: allTools.map { ($0.definition.name, $0) })
    }

    /// Run autonomously until the agent calls `terminate` or limits are hit.
    @discardableResult
    func run(goal: String) async throws -> AgentExecutionReport {
        resetTrace()
        let context = try await executor.captureContext(perceptionMode: configuration.perceptionMode)
        let userMessage = ConversationMessage(
            role: .user,
            content: userContent(header: "Goal: \(goal)\n\nCurrent UI state:", context: context)
        )
        history = [userMessage]
        return try await runLoop(goal: goal)
    }

    /// Execute a single user instruction (step-by-step mode).
    @discardableResult
    func step(_ instruction: String) async throws -> AgentExecutionReport {
        try await step(instruction, expecting: nil)
    }

    func step(_ instruction: String, expecting successCriterion: String) async throws -> AgentExecutionReport {
        try await step(instruction, expecting: Optional(successCriterion))
    }

    /// Execute a single user instruction with an explicit success criterion.
    ///
    /// Use this when the default success heuristic is ambiguous — e.g. when tapping a button
    /// navigates away so the button disappears, or when the post-action screen name differs
    /// from what a small model might expect.
    ///
    /// ```swift
    /// try await agent.step("Tap Sign Out", expecting: "The login screen is visible")
    /// ```
    @discardableResult
    func step(_ instruction: String, expecting successCriterion: String?) async throws -> AgentExecutionReport {
        resetTrace()
        let context = try await executor.captureContext(perceptionMode: configuration.perceptionMode)
        var header = """
            Carry out the following instruction, then call terminate.
            Instruction: \(instruction)

            Success criteria:
            - The instruction is complete when the UI state returned after your last action \
            reflects what was asked — a new screen appeared, text is visible in a field, \
            a button state changed, etc. Reading the auto-updated UI state is sufficient; \
            do NOT perform extra actions just to confirm.
            - If the instruction has multiple parts (e.g. fill a form, then tap a button), \
            complete each part in order before terminating.
            - Call terminate(success: true) once everything is done and the UI confirms it.
            - Call terminate(success: false, reason: <why>) only if an element cannot be found \
            or an action had no effect after one scroll-and-retry.
            """
        if let criterion = successCriterion {
            header += "\n- Expected result: \(criterion)"
        }
        header += "\n\nCurrent UI state:"
        let userMessage = ConversationMessage(
            role: .user,
            content: userContent(header: header, context: context)
        )
        history.append(userMessage)
        return try await runLoop(goal: instruction)
    }

    /// Evaluate a boolean assertion against the current UI state.
    @discardableResult
    func assert(_ condition: String) async throws -> AgentExecutionReport {
        resetTrace()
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
        return try await runLoop(goal: condition)
    }

    // MARK: - Private

    private func log(_ message: String) {
        guard configuration.enableLogging else { return }
        logger.debug("\(message, privacy: .public)")
    }

    private func resetTrace() {
        executionSteps = []
        stepCounter = 0
        runStartTime = Date()
        totalInputTokens = 0
        totalOutputTokens = 0
        consecutiveToolFailures = 0
        lastToolCallWasFailure = false
        lastSuccessfulCallKey = nil
    }

    private func runLoop(goal: String) async throws -> AgentExecutionReport {
        log("▶ goal: \"\(goal)\"")
        do {
            try await loop()
            let elapsed = String(format: "%.1f", Date().timeIntervalSince(runStartTime))
            log("✓ finished in \(elapsed)s")
            let report = buildReport(goal: goal, outcome: .success(reason: "Goal achieved"))
            lastExecutionReport = report
            return report
        } catch {
            let elapsed = String(format: "%.1f", Date().timeIntervalSince(runStartTime))
            log("✗ failed in \(elapsed)s: \(failureReason(from: error))")
            let report = buildReport(goal: goal, outcome: .failure(reason: failureReason(from: error)))
            lastExecutionReport = report
            throw error
        }
    }

    private func buildReport(goal: String, outcome: AgentExecutionReport.Outcome) -> AgentExecutionReport {
        let usage: TokenUsage? = totalInputTokens > 0 || totalOutputTokens > 0
            ? TokenUsage(inputTokens: totalInputTokens, outputTokens: totalOutputTokens)
            : nil
        return AgentExecutionReport(
            goal: goal,
            steps: executionSteps,
            outcome: outcome,
            duration: Date().timeIntervalSince(runStartTime),
            totalTokenUsage: usage
        )
    }

    private func failureReason(from error: Error) -> String {
        switch error {
        case UIXCuteError.agentTerminatedWithFailure(let reason): return reason
        case UIXCuteError.assertionFailed(let reason): return reason
        default: return error.localizedDescription
        }
    }

    private func loop() async throws {
        let deadline = Date().addingTimeInterval(configuration.totalTimeout)
        var steps = 0

        while steps < configuration.maxSteps {
            if Date() > deadline {
                throw UIXCuteError.timeout(configuration.totalTimeout)
            }

            let outgoing = historyDroppingStaleContext()
            log("[step \(steps)] → converse: \(outgoing.count) messages, \(tools.count) tools")
            let response: AgentTurnResult = try await client.converse(
                system: systemPrompt,
                messages: outgoing,
                tools: tools.values.map { $0.definition }
            )
            if let usage = response.tokenUsage {
                totalInputTokens += usage.inputTokens
                totalOutputTokens += usage.outputTokens
                log("[step \(steps)] tokens: in=\(usage.inputTokens) out=\(usage.outputTokens) (run total: in=\(totalInputTokens) out=\(totalOutputTokens))")
            }
            let responseText = response.content.compactMap {
                if case .text(let t) = $0, !t.isEmpty { return t } else { return nil }
            }.joined(separator: " ")
            let toolNames = response.toolCalls.map(\.name).joined(separator: ", ")
            log("[step \(steps)] ← stopReason=\(response.stopReason) | toolCalls: [\(toolNames)]")
            if !responseText.isEmpty {
                log("[step \(steps)] message: \"\(responseText)\"")
            }

            // Append assistant turn to history using the original block order from Bedrock.
            history.append(ConversationMessage(role: .assistant, content: response.content))

            if response.stopReason == .endTurn && response.toolCalls.isEmpty {
                // Model finished without calling terminate — treat as implicit success
                executionSteps.append(ToolExecutionStep(
                    stepIndex: stepCounter,
                    toolName: "(implicit success)",
                    input: [:],
                    resultSummary: "Model ended turn without tool calls."
                ))
                stepCounter += 1
                return
            }

            // Execute each tool call and collect results
            var toolResultContents: [MessageContent] = []
            var turnHadRealAction = false
            for call in response.toolCalls {
                let inputDesc = call.input.map { "\($0.key): \"\($0.value)\"" }.sorted().joined(separator: ", ")
                log("[step \(steps)] ⚙ \(call.name)(\(inputDesc))")
                let result = try await executeToolCall(call)

                let resultSummary: String
                switch result {
                case .terminate(let success, let reason):
                    resultSummary = success ? "Test terminated successfully." : "Test terminated: \(reason)"
                case .success(let contents):
                    resultSummary = contents.compactMap {
                        if case .text(let s) = $0 { return s } else { return nil }
                    }.joined(separator: "\n")
                }
                log("[step \(steps)] ✓ \(call.name) \(call.input) → \"\(resultSummary.prefix(120))\"...")
                executionSteps.append(ToolExecutionStep(
                    stepIndex: stepCounter,
                    toolName: call.name,
                    input: call.input,
                    resultSummary: resultSummary
                ))
                stepCounter += 1

                switch result {
                case .terminate(let success, let reason):
                    consecutiveToolFailures = 0
                    let summary = success ? "Test terminated successfully." : "Test terminated: \(reason)"
                    toolResultContents.append(.toolResult(id: call.id, content: [.text(summary)], isError: !success))
                    history.append(ConversationMessage(role: .user, content: toolResultContents))
                    if success {
                        return
                    } else {
                        throw UIXCuteError.agentTerminatedWithFailure(reason: reason)
                    }
                case .success(let contents):
                    if !lastToolCallWasFailure {
                        turnHadRealAction = true
                    }
                    // Repeated-action detection: warn when the model calls the same tool with the
                    // same input as the previous real (non-error) action. Only fires on genuine
                    // successes — xcuiError corrective turns don't count.
                    var resultContents = Array(contents)
                    if !lastToolCallWasFailure {
                        let key = callKey(call)
                        if key == lastSuccessfulCallKey {
                            resultContents.insert(.text(
                                "You already performed this exact action — do not repeat it; move to the next part of the goal."
                            ), at: 0)
                        }
                        lastSuccessfulCallKey = key
                    }
                    // Auto-append fresh UI state so the model observes the post-action screen
                    // without spending a turn on `getContext`. `getContext` already includes it.
                    if call.name != GetContextTool.toolName {
                        resultContents.append(contentsOf: await freshContextBlocks())
                    }
                    toolResultContents.append(.toolResult(id: call.id, content: resultContents, isError: false))
                }
            }

            // Count consecutive failures once per LLM turn, not once per tool call in a batch.
            // A turn where any tool call succeeded (real action) resets the counter; a turn where
            // every call was an xcuiError increments it by one regardless of batch size.
            if turnHadRealAction {
                consecutiveToolFailures = 0
            } else {
                consecutiveToolFailures += 1
                let limit = configuration.maxConsecutiveToolFailures
                if limit > 0 && consecutiveToolFailures >= limit {
                    throw UIXCuteError.consecutiveToolFailuresExceeded(count: consecutiveToolFailures)
                }
            }

            if !toolResultContents.isEmpty {
                // Step-budget awareness: once ≥ 75% of maxSteps are consumed, warn the model so
                // it wraps up rather than spinning until the hard limit kills the run.
                let stepsRemaining = configuration.maxSteps - steps - 1
                let budgetThreshold = max(1, configuration.maxSteps / 4)
                if stepsRemaining <= budgetThreshold,
                   case .toolResult(let bid, var bcontent, let berr) = toolResultContents[0] {
                    bcontent.insert(.text(
                        "Only \(stepsRemaining) step\(stepsRemaining == 1 ? "" : "s") remain — finish the goal or call terminate."
                    ), at: 0)
                    toolResultContents[0] = .toolResult(id: bid, content: bcontent, isError: berr)
                }
                history.append(ConversationMessage(role: .user, content: toolResultContents))
            }

            steps += 1
        }

        throw UIXCuteError.maxStepsExceeded(steps: configuration.maxSteps)
    }

    /// Captures fresh UI state to append to an action's tool result, so the model observes the
    /// post-action screen without calling `getContext`. The action already succeeded, so a capture
    /// failure is reported as text rather than aborting the run. Stale trees/screenshots from
    /// earlier turns are collapsed by `historyDroppingStaleContext`, keeping token cost O(n).
    private func freshContextBlocks() async -> [MessageContent] {
        do {
            let context = try await executor.captureContext(perceptionMode: configuration.perceptionMode)
            return context.truncatingTree(maxLines: configuration.maxAccessibilityTreeLines).contentBlocks()
        } catch {
            return [.text("(could not capture updated UI state: \(error.localizedDescription))")]
        }
    }

    private func userContent(header: String, context: UIContext) -> [MessageContent] {
        let capped = context.truncatingTree(maxLines: configuration.maxAccessibilityTreeLines)
        var textParts: [String] = [header]
        if let tree = capped.accessibilityTree {
            textParts.append("\(accessibilityTreeMarker)\n\(tree)")
        } else if capped.screenshotBase64 == nil {
            textParts.append("(no UI context available)")
        }
        var blocks: [MessageContent] = [.text(textParts.joined(separator: "\n\n"))]
        if let b64 = capped.screenshotBase64 {
            blocks.append(.image(base64: b64))
        }
        return blocks
    }

    private func historyDroppingStaleContext() -> [ConversationMessage] {
        let trimmed = droppingStaleAccessibilityTrees(from: droppingStaleScreenshots(from: history))
        return cappingHistory(trimmed, maxMessagePairs: configuration.maxHistoryMessagePairs)
    }

    /// Returns a stable string key for a tool call used by repeated-action detection.
    private func callKey(_ call: ToolCall) -> String {
        let pairs = call.input.sorted { $0.key < $1.key }
            .map { "\($0.key)=\(String(describing: $0.value))" }
            .joined(separator: ",")
        return "\(call.name)|\(pairs)"
    }

    private func executeToolCall(_ call: ToolCall) async throws -> ToolExecutionResult {
        guard let tool = tools[call.name] else {
            lastToolCallWasFailure = false
            return .success([.text("Unknown tool '\(call.name)' — skipping.")])
        }
        do {
            let result = try await tool.execute(input: call.input, executor: executor)
            lastToolCallWasFailure = false
            return result
        } catch let error as UIXCuteError {
            // xcuiError (element not found) → corrective message so the model can self-correct on
            // the next turn instead of aborting the run. Auto-context appends the fresh tree.
            // All other UIXCuteErrors (terminate, timeout, assertion) still propagate.
            if case .xcuiError(let underlying) = error {
                lastToolCallWasFailure = true
                return .success([.text(
                    "Action failed: \(underlying.localizedDescription). " +
                    "Re-read the current UI state below and choose a different element or approach."
                )])
            }
            throw error
        } catch {
            lastToolCallWasFailure = false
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

// MARK: - Accessibility-tree history trimming (free functions for testability)

/// Marker that prefixes every accessibility-tree section embedded in a text block.
/// Shared by `AgentLoop.userContent`, `UIContext.contentBlocks`, and the trimming below.
let accessibilityTreeMarker = "## Accessibility Tree"

/// Marker that prefixes a SpringBoard system-alert section appended by `XCUIActionExecutor`.
/// Included in context-block counting so stale alert sections are trimmed alongside stale trees.
let systemAlertMarker = "## System Alert (SpringBoard)"

/// Placeholder substituted for a stale accessibility-tree section.
private let staleTreePlaceholder = "[earlier UI state removed — see latest accessibility tree below]"

/// Returns `history` with every accessibility-tree section except the most recent collapsed
/// to a short placeholder. Only the tree portion of a text block is removed — any text that
/// precedes the marker (e.g. the goal header) is preserved. Keeps tree token cost O(n) instead
/// of O(n²) across steps, mirroring `droppingStaleScreenshots` for text-only backends.
func droppingStaleAccessibilityTrees(from history: [ConversationMessage]) -> [ConversationMessage] {
    let total = history.flatMap(\.content).reduce(0) { $0 + treeBlockCount(in: $1) }
    guard total > 1 else { return history }
    let toReplace = total - 1
    var replaced = 0
    return history.map { message in
        ConversationMessage(
            role: message.role,
            content: message.content.map { replacingStaleTree(in: $0, toReplace: toReplace, replaced: &replaced) }
        )
    }
}

private func treeBlockCount(in block: MessageContent) -> Int {
    switch block {
    case .text(let t):
        // Count blocks that contain a tree section, an alert section, or both — each snapshot
        // occupies exactly one block regardless of which markers are present.
        return (t.contains(accessibilityTreeMarker) || t.contains(systemAlertMarker)) ? 1 : 0
    case .toolResult(_, let nested, _):  return nested.reduce(0) { $0 + treeBlockCount(in: $1) }
    default:                             return 0
    }
}

private func replacingStaleTree(in block: MessageContent, toReplace: Int, replaced: inout Int) -> MessageContent {
    switch block {
    case .text(let t):
        // Match blocks that carry either a tree section or a SpringBoard alert section (or both).
        // In .screenshotOnly mode the block may contain only the alert marker (no tree marker).
        let hasTree = t.contains(accessibilityTreeMarker)
        let hasAlert = t.contains(systemAlertMarker)
        guard (hasTree || hasAlert), replaced < toReplace else { return block }
        replaced += 1
        // Split on whichever marker comes first so the prefix (e.g. goal header) is preserved.
        let splitMarker = hasTree ? accessibilityTreeMarker : systemAlertMarker
        let prefix = t.components(separatedBy: splitMarker)[0]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return .text(prefix.isEmpty ? staleTreePlaceholder : "\(prefix)\n\n\(staleTreePlaceholder)")
    case .toolResult(let id, let nested, let isError):
        return .toolResult(
            id: id,
            content: nested.map { replacingStaleTree(in: $0, toReplace: toReplace, replaced: &replaced) },
            isError: isError
        )
    default:
        return block
    }
}

// MARK: - History window cap (free function for testability)

/// Placeholder substituted for the elided middle of a capped history.
let cappedHistoryPlaceholder = "[earlier conversation history removed to stay within context limit]"

/// Returns `history` capped to `maxMessagePairs` assistant↔tool-result pairs, always keeping
/// the first message (the goal). When the history is within the limit it is returned unchanged.
/// Middle messages that are elided are replaced with a single placeholder user message so the
/// model still receives a syntactically valid conversation.
///
/// A "pair" is one assistant turn plus the following user turn (tool results + auto-context),
/// so `maxMessagePairs = 5` keeps up to 10 messages after the goal.
func cappingHistory(_ history: [ConversationMessage], maxMessagePairs: Int?) -> [ConversationMessage] {
    guard let limit = maxMessagePairs, limit > 0 else { return history }
    // history[0] = initial goal message; the rest are assistant/user pairs.
    let tail = history.dropFirst()
    let maxTailMessages = limit * 2
    guard tail.count > maxTailMessages else { return history }
    let kept = Array(tail.suffix(maxTailMessages))
    let placeholder = ConversationMessage(
        role: .user,
        content: [.text(cappedHistoryPlaceholder)]
    )
    return [history[0], placeholder] + kept
}
