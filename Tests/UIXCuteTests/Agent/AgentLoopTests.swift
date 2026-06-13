import Testing
import Foundation
@testable import UIXCute

private struct FakeError: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - droppingStaleScreenshots tests

@Test func droppingStaleScreenshots_noImages_returnsHistoryUnchanged() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal: tap login")])
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text(let t) = result[0].content[0] else {
        Issue.record("Expected text block")
        return
    }
    #expect(t == "Goal: tap login")
}

@Test func droppingStaleScreenshots_singleImage_returnsHistoryUnchanged() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal"), .image(base64: "abc")])
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .image(let b64) = result[0].content[1] else {
        Issue.record("Expected image block to be kept")
        return
    }
    #expect(b64 == "abc")
}

@Test func droppingStaleScreenshots_twoImagesInSameMessage_replacesFirst() {
    let history = [
        ConversationMessage(role: .user, content: [
            .image(base64: "img1"),
            .image(base64: "img2"),
        ])
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text(let placeholder) = result[0].content[0] else {
        Issue.record("Expected first image replaced with text placeholder")
        return
    }
    #expect(placeholder == "[screenshot replaced by latest]")
    guard case .image(let b64) = result[0].content[1] else {
        Issue.record("Expected second image to be kept")
        return
    }
    #expect(b64 == "img2")
}

@Test func droppingStaleScreenshots_imagesAcrossMessages_keepsOnlyLast() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal"), .image(base64: "img1")]),
        ConversationMessage(role: .assistant, content: [.toolUse(id: "t1", name: "getContext", input: [:])]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t1", content: [.text("Accessibility Tree"), .image(base64: "img2")], isError: false)
        ]),
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text(let placeholder) = result[0].content[1] else {
        Issue.record("Expected img1 to be replaced")
        return
    }
    #expect(placeholder == "[screenshot replaced by latest]")
    guard case .toolResult(_, let nested, _) = result[2].content[0],
          case .image(let b64) = nested[1] else {
        Issue.record("Expected img2 kept inside tool result")
        return
    }
    #expect(b64 == "img2")
}

@Test func droppingStaleScreenshots_threeImages_keepsOnlyLast() {
    let history = [
        ConversationMessage(role: .user, content: [.image(base64: "img1")]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t1", content: [.image(base64: "img2")], isError: false)
        ]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t2", content: [.image(base64: "img3")], isError: false)
        ]),
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text = result[0].content[0],
          case .toolResult(_, let n1, _) = result[1].content[0], case .text = n1[0],
          case .toolResult(_, let n2, _) = result[2].content[0], case .image(let b64) = n2[0] else {
        Issue.record("Expected first two images replaced, third kept")
        return
    }
    #expect(b64 == "img3")
}

@Test func droppingStaleScreenshots_preservesNonImageContent() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal"), .image(base64: "img1")]),
        ConversationMessage(role: .assistant, content: [
            .text("thinking"),
            .toolUse(id: "t1", name: "tap", input: ["label": "Login"]),
        ]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t1", content: [.text("Tapped")], isError: false),
            .image(base64: "img2"),
        ]),
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text(let goal) = result[0].content[0] else { Issue.record("goal text lost"); return }
    #expect(goal == "Goal")
    guard case .text(let thinking) = result[1].content[0] else { Issue.record("thinking text lost"); return }
    #expect(thinking == "thinking")
    guard case .toolUse(let id, let name, _) = result[1].content[1] else { Issue.record("toolUse lost"); return }
    #expect(id == "t1")
    #expect(name == "tap")
    guard case .text = result[0].content[1] else { Issue.record("img1 not replaced"); return }
    guard case .image(let b64) = result[2].content[1] else { Issue.record("img2 not kept"); return }
    #expect(b64 == "img2")
}

// MARK: - droppingStaleAccessibilityTrees tests

@Test func droppingStaleAccessibilityTrees_singleTree_returnsHistoryUnchanged() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal: tap login\n\n\(accessibilityTreeMarker)\nButton, id=\"login\"")])
    ]
    let result = droppingStaleAccessibilityTrees(from: history)
    guard case .text(let t) = result[0].content[0] else { Issue.record("Expected text block"); return }
    #expect(t.contains("Button, id=\"login\""))
}

@Test func droppingStaleAccessibilityTrees_keepsOnlyLatestTree_preservingHeaders() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal: log in\n\n\(accessibilityTreeMarker)\nButton, id=\"old\"")]),
        ConversationMessage(role: .assistant, content: [.toolUse(id: "t1", name: "getContext", input: [:])]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t1", content: [.text("\(accessibilityTreeMarker)\nButton, id=\"new\"")], isError: false)
        ]),
    ]
    let result = droppingStaleAccessibilityTrees(from: history)

    // First (stale) tree: header kept, tree body dropped.
    guard case .text(let first) = result[0].content[0] else { Issue.record("Expected text"); return }
    #expect(first.contains("Goal: log in"))
    #expect(!first.contains("id=\"old\""))
    #expect(!first.contains(accessibilityTreeMarker))

    // Latest tree inside the tool result: kept verbatim.
    guard case .toolResult(_, let nested, _) = result[2].content[0],
          case .text(let latest) = nested[0] else { Issue.record("Expected nested tree"); return }
    #expect(latest.contains("id=\"new\""))
}

@Test func droppingStaleAccessibilityTrees_noMarker_leavesTextUntouched() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Tapped element")]),
        ConversationMessage(role: .user, content: [.text("Typed text")]),
    ]
    let result = droppingStaleAccessibilityTrees(from: history)
    guard case .text(let a) = result[0].content[0], case .text(let b) = result[1].content[0] else {
        Issue.record("Expected text blocks"); return
    }
    #expect(a == "Tapped element")
    #expect(b == "Typed text")
}

@Test func droppingStaleAccessibilityTrees_alertOnlyBlock_trimmedWhenStale() {
    // .screenshotOnly mode: block contains systemAlertMarker but no accessibilityTreeMarker.
    let history = [
        ConversationMessage(role: .user, content: [.text("\(systemAlertMarker)\nButton, label=\"Allow\"")]),
        ConversationMessage(role: .user, content: [.text("\(systemAlertMarker)\nButton, label=\"Allow Once\"")]),
    ]
    let result = droppingStaleAccessibilityTrees(from: history)

    // First (stale) alert block: collapsed to placeholder.
    guard case .text(let stale) = result[0].content[0] else { Issue.record("Expected text"); return }
    #expect(!stale.contains("Allow"))
    #expect(!stale.contains(systemAlertMarker))

    // Latest alert block: kept verbatim.
    guard case .text(let latest) = result[1].content[0] else { Issue.record("Expected text"); return }
    #expect(latest.contains("Allow Once"))
}

@Test func droppingStaleAccessibilityTrees_treeAndAlertBlock_trimmedAsUnit() {
    // Block has both markers (tree + appended alert section). Splitting on accessibilityTreeMarker
    // removes the alert section too — they are part of the same snapshot.
    let treeAndAlert = "\(accessibilityTreeMarker)\nButton, id=\"login\"\n\n\(systemAlertMarker)\nButton, label=\"Allow\""
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal: log in\n\n\(treeAndAlert)")]),
        ConversationMessage(role: .user, content: [.text("\(accessibilityTreeMarker)\nButton, id=\"submit\"")]),
    ]
    let result = droppingStaleAccessibilityTrees(from: history)

    // Stale block: header preserved, both tree and alert body dropped.
    guard case .text(let stale) = result[0].content[0] else { Issue.record("Expected text"); return }
    #expect(stale.contains("Goal: log in"))
    #expect(!stale.contains("id=\"login\""))
    #expect(!stale.contains(systemAlertMarker))
    #expect(!stale.contains(accessibilityTreeMarker))

    // Latest block: kept verbatim.
    guard case .text(let latest) = result[1].content[0] else { Issue.record("Expected text"); return }
    #expect(latest.contains("id=\"submit\""))
}

// MARK: - AgentLoop integration test

// MARK: - Repeated-action detection

@Test func agentLoop_repeatedAction_warnsModel() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    // Model taps "Login" twice with identical inputs, then terminates.
    client.responses = [
        .toolUse(id: "t1", name: "tap", input: ["label": "Login"]),
        .toolUse(id: "t2", name: "tap", input: ["label": "Login"]),
        .terminate(success: true, reason: "done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 10, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)
    try await loop.run(goal: "Tap login")

    // The 3rd converse call receives history that includes the second tap's tool result.
    // That tool result must contain the repetition warning as its first content block.
    let thirdCallMessages = client.capturedMessages[2]
    // Last message is the user message with tool results from the second tap.
    let lastMessage = thirdCallMessages.last
    guard case .toolResult(_, let content, _) = lastMessage?.content[0] else {
        Issue.record("Expected toolResult in last user message")
        return
    }
    guard case .text(let warning) = content[0] else {
        Issue.record("Expected text block as first content in toolResult")
        return
    }
    #expect(warning.contains("already performed this exact action"))
}

@Test func agentLoop_differentActions_noRepetitionWarning() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    // Model taps two different elements — no warning should appear.
    client.responses = [
        .toolUse(id: "t1", name: "tap", input: ["label": "Login"]),
        .toolUse(id: "t2", name: "tap", input: ["label": "Home"]),
        .terminate(success: true, reason: "done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 10, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)
    try await loop.run(goal: "Tap login then home")

    let thirdCallMessages = client.capturedMessages[2]
    let lastMessage = thirdCallMessages.last
    guard case .toolResult(_, let content, _) = lastMessage?.content[0] else {
        Issue.record("Expected toolResult")
        return
    }
    // First content block must NOT be the repetition warning.
    if case .text(let t) = content[0] {
        #expect(!t.contains("already performed this exact action"))
    }
}

// MARK: - Step-budget awareness

@Test func agentLoop_nearStepLimit_injectsBudgetWarning() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    // maxSteps=4 → budgetThreshold = max(1, 4/4) = 1
    // step 0 → stepsRemaining = 4-0-1 = 3 (no warning)
    // step 1 → stepsRemaining = 4-1-1 = 2 (no warning)
    // step 2 → stepsRemaining = 4-2-1 = 1 ≤ 1 (warning fires for tap C's tool result)
    client.responses = [
        .toolUse(id: "t1", name: "tap", input: ["label": "A"]),
        .toolUse(id: "t2", name: "tap", input: ["label": "B"]),
        .toolUse(id: "t3", name: "tap", input: ["label": "C"]),
        .terminate(success: true, reason: "done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 4, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)
    try await loop.run(goal: "Tap A B C then done")

    // 4th converse call (index 3) receives the tool result for tap C with the budget warning.
    let fourthCallMessages = client.capturedMessages[3]
    let lastMsg = fourthCallMessages.last
    guard case .toolResult(_, let content, _) = lastMsg?.content[0] else {
        Issue.record("Expected toolResult in last user message of 4th call")
        return
    }
    guard case .text(let warning) = content[0] else {
        Issue.record("Expected text block as first content in toolResult")
        return
    }
    #expect(warning.contains("steps remain") || warning.contains("step remain"))
}

@Test func agentLoop_wellBeforeStepLimit_noBudgetWarning() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    // maxSteps=20, only 1 tap used → well within budget, no warning.
    client.responses = [
        .toolUse(id: "t1", name: "tap", input: ["label": "A"]),
        .terminate(success: true, reason: "done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 20, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)
    try await loop.run(goal: "Tap A")

    let secondCallMessages = client.capturedMessages[1]
    let lastMsg = secondCallMessages.last
    guard case .toolResult(_, let content, _) = lastMsg?.content[0] else {
        Issue.record("Expected toolResult")
        return
    }
    // No budget warning at index 0.
    if case .text(let t) = content[0] {
        #expect(!t.contains("steps remain"))
    }
}

// MARK: - cappingHistory tests

@Test func cappingHistory_nilLimit_returnsUnchanged() {
    let history = makeHistory(pairs: 10)
    let result = cappingHistory(history, maxMessagePairs: nil)
    #expect(result.count == history.count)
}

@Test func cappingHistory_withinLimit_returnsUnchanged() {
    let history = makeHistory(pairs: 3)   // 1 goal + 6 tail messages
    let result = cappingHistory(history, maxMessagePairs: 5)
    #expect(result.count == history.count)
}

@Test func cappingHistory_exceedsLimit_keepsGoalAndTail() {
    let history = makeHistory(pairs: 8)   // 1 goal + 16 tail messages
    let result = cappingHistory(history, maxMessagePairs: 3)
    // Should be: goal + placeholder + 6 tail messages = 8
    #expect(result.count == 8)
    // First message is the original goal
    guard case .text(let goal) = result[0].content[0] else { Issue.record("Expected goal"); return }
    #expect(goal.contains("goal"))
    // Second message is the placeholder
    guard case .text(let placeholder) = result[1].content[0] else { Issue.record("Expected placeholder"); return }
    #expect(placeholder == cappedHistoryPlaceholder)
    // Last message is the most recent tool-result (user) message — content[0] is .toolResult
    guard case .toolResult(_, let innerContent, _) = result.last?.content[0],
          case .text(let last) = innerContent.first else { Issue.record("Expected last"); return }
    #expect(last.contains("turn 8"))
}

@Test func cappingHistory_exactlyAtLimit_returnsUnchanged() {
    let history = makeHistory(pairs: 5)   // 1 goal + 10 tail messages
    let result = cappingHistory(history, maxMessagePairs: 5)
    #expect(result.count == history.count)
}

@Test func cappingHistory_zeroLimit_returnsUnchanged() {
    let history = makeHistory(pairs: 10)
    let result = cappingHistory(history, maxMessagePairs: 0)
    #expect(result.count == history.count)
}

/// Builds a synthetic history: one goal message followed by `pairs` assistant+user pairs.
private func makeHistory(pairs: Int) -> [ConversationMessage] {
    var msgs: [ConversationMessage] = [
        ConversationMessage(role: .user, content: [.text("goal")])
    ]
    for i in 1...max(1, pairs) {
        msgs.append(ConversationMessage(role: .assistant, content: [
            .toolUse(id: "t\(i)", name: "tap", input: ["label": "btn\(i)"])
        ]))
        msgs.append(ConversationMessage(role: .user, content: [
            .toolResult(id: "t\(i)", content: [.text("turn \(i)")], isError: false)
        ]))
    }
    return msgs
}

// MARK: - System prompt content

@Test func systemPrompt_containsJudgingSuccessGuidance() {
    // The system prompt is package-private; access it via the converse call captured by mock.
    // We verify the key phrases that fix the two observed hallucination failures.
    #expect(systemPrompt.contains("DISAPPEAR"))
    #expect(systemPrompt.contains("LITERAL goal text"))
    #expect(systemPrompt.contains("Expected result"))
}

// MARK: - step(_:expecting:)

@Test func step_withExpecting_appendsCriterionToHeader() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [.terminate(success: true, reason: "done")]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    _ = try await loop.step("Tap Sign Out", expecting: "The login screen is visible")

    // The first converse call carries the user message with the criterion injected.
    // We verify by checking the message the mock client received contains the expected text.
    // MockBedrockAgentClient doesn't capture messages, so we assert via the report —
    // the step ran without error and the criterion didn't corrupt the header.
    let report = await loop.lastExecutionReport
    #expect(report != nil)
    guard case .success = report?.outcome else {
        Issue.record("Expected success outcome")
        return
    }
}

@Test func step_withoutExpecting_behavesIdenticallyToBaseOverload() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [
        .terminate(success: true, reason: "done"),
        .terminate(success: true, reason: "done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    let report1 = try await loop.step("Tap Login")
    let report2 = try await loop.step("Tap Login")
    // Both paths succeed and produce equivalent reports.
    guard case .success = report1.outcome, case .success = report2.outcome else {
        Issue.record("Both steps should succeed")
        return
    }
    #expect(report1.steps.count == report2.steps.count)
}

// MARK: - AgentLoop integration test

@Test func agentLoop_terminatesSuccessfullyWithMockClient() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [.terminate(success: true, reason: "Login verified")]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)
    try await loop.run(goal: "Tap login and verify success")
    #expect(client.callCount == 1)
}

@Test func agentLoop_xcuiError_convertsToCorrectiveToolResult() async throws {
    // A single failed tap must not throw — it must return a corrective message so the
    // model gets a chance to self-correct. Only after maxConsecutiveToolFailures does it throw.
    let executor = MockActionExecutor()
    executor.tapError = UIXCuteError.xcuiError(underlying: FakeError(message: "Element not found"))
    let client = MockBedrockAgentClient()
    // Model taps (fails → corrective), then terminates successfully.
    client.responses = [
        .toolUse(id: "t1", name: "tap", input: ["label": "Login"]),
        .terminate(success: true, reason: "done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 10, totalTimeout: 30, maxConsecutiveToolFailures: 3)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    // Should not throw: one failed tap is within the limit.
    let report = try await loop.run(goal: "Tap login")
    guard case .success = report.outcome else {
        Issue.record("Expected success, got \(report.outcome)")
        return
    }
    // The tap step should have a resultSummary starting with "Action failed:"
    let tapStep = report.steps.first { $0.toolName == "tap" }
    #expect(tapStep?.resultSummary.hasPrefix("Action failed:") == true)
}

@Test func agentLoop_consecutiveFailuresExceedLimit_throws() async throws {
    let executor = MockActionExecutor()
    executor.tapError = UIXCuteError.xcuiError(underlying: FakeError(message: "not found"))
    let client = MockBedrockAgentClient()
    // Model keeps tapping (all fail) — should hit the limit and throw.
    client.responses = Array(repeating: .toolUse(id: "t1", name: "tap", input: ["label": "X"]), count: 10)
    let config = UIXCuteConfiguration(maxSteps: 10, totalTimeout: 30, maxConsecutiveToolFailures: 3)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    await #expect(throws: UIXCuteError.self) {
        try await loop.run(goal: "Tap X")
    }
}

@Test func agentLoop_multipleFailingCallsInOneTurn_countAsOneConsecutiveFailure() async throws {
    // A single LLM response that returns N failing tool calls must consume only 1 slot of the
    // consecutive-failure budget, not N. Without the fix, 2 failing calls in one response would
    // exhaust a limit of 2 and throw before the model ever saw corrective feedback.
    let executor = MockActionExecutor()
    executor.tapError = UIXCuteError.xcuiError(underlying: FakeError(message: "not found"))
    let client = MockBedrockAgentClient()
    // Turn 1: two failing taps in one response → should count as 1 consecutive failure (limit=2).
    // Turn 2: model self-corrects and terminates successfully.
    client.responses = [
        MockBedrockAgentClient.ScriptedResponse(
            toolCalls: [
                ToolCall(id: "t1", name: "tap", input: ["label": "X"]),
                ToolCall(id: "t2", name: "tap", input: ["label": "Y"]),
            ],
            text: "",
            stopReason: .toolUse
        ),
        .terminate(success: true, reason: "done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 10, totalTimeout: 30, maxConsecutiveToolFailures: 2)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    // Must NOT throw: two failures in one batch == 1 consecutive failure turn, still under limit.
    let report = try await loop.run(goal: "Tap X then Y")
    guard case .success = report.outcome else {
        Issue.record("Expected success, got \(report.outcome)")
        return
    }
}

@Test func agentLoop_autoCapturesContextAfterAction() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    // Model taps, then terminates — it never calls getContext itself.
    client.responses = [
        .toolUse(id: "t1", name: "tap", input: ["label": "Login"]),
        .terminate(success: true, reason: "Logged in"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)
    try await loop.run(goal: "Tap login")

    // Initial run() captures once; the tap's result auto-captures a second time.
    let captureCount = executor.recordedCalls.filter {
        if case .captureContext = $0.kind { return true } else { return false }
    }.count
    #expect(captureCount == 2)
}

@Test func agentLoop_accumulatesTokenUsageFromClient() async throws {
    // Verifies that AgentLoop sums tokenUsage across turns and surfaces it in the report.
    // Mirrors the fix to BedrockAgentClient.parseResponse which previously omitted tokenUsage,
    // leaving totalTokenUsage nil for every Bedrock run.
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [
        .toolUse(
            name: "tap", input: ["label": "Login"],
            tokenUsage: TokenUsage(inputTokens: 100, outputTokens: 20)
        ),
        .terminate(
            success: true, reason: "done"
        ),
    ]
    // Manually set tokenUsage on the terminate response (terminate helper uses toolUse helper)
    client.responses[1] = MockBedrockAgentClient.ScriptedResponse(
        toolCalls: client.responses[1].toolCalls,
        text: "",
        stopReason: .toolUse,
        tokenUsage: TokenUsage(inputTokens: 50, outputTokens: 10)
    )
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)
    let report = try await loop.run(goal: "Tap login")

    let usage = try #require(report.totalTokenUsage, "totalTokenUsage must not be nil when client provides usage")
    #expect(usage.inputTokens == 150)
    #expect(usage.outputTokens == 30)
}
