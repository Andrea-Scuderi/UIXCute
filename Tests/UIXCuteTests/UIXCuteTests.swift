import Testing
import Darwin
@testable import UIXCute

// MARK: - BedrockAgentClient credential path tests

@Test func bedrockClientUsesDefaultCredentialsWhenNoApiKey() {
    unsetenv("BEDROCK_API_KEY")
    // Exercises the `.default` credential provider path — must not crash.
    let client = BedrockAgentClient(model: .claudeHaiku, region: nil)
    _ = client  // keep alive
}

@Test func bedrockClientUsesApiKeyWhenEnvVarIsSet() {
    setenv("BEDROCK_API_KEY", "test-bedrock-key", 1)
    defer { unsetenv("BEDROCK_API_KEY") }
    // Exercises the `.empty` credential + `x-api-key` header path — must not crash.
    let client = BedrockAgentClient(model: .claudeHaiku, region: nil)
    _ = client  // keep alive
}

// MARK: - Configuration tests

@Test func defaultConfigurationHasExpectedValues() {
    let config = UIXCuteConfiguration.default
    #expect(config.maxSteps == 40)
    #expect(config.perceptionMode == .accessibilityTree)
    #expect(config.region == nil)
}

@Test func configurationIsOverridable() {
    let config = UIXCuteConfiguration(
        model: .claudeSonnet35,
        region: "eu-west-1",
        maxSteps: 10,
        stepTimeout: 5,
        totalTimeout: 60,
        perceptionMode: .screenshotAndAccessibilityTree
    )
    #expect(config.maxSteps == 10)
    #expect(config.region == "eu-west-1")
}

// MARK: - BedrockModel tests

@Test func bedrockModelIdsAreCorrect() {
    #expect(BedrockModel.claudeHaiku.modelId == "anthropic.claude-3-haiku-20240307-v1:0")
    #expect(BedrockModel.claudeSonnet35.modelId == "anthropic.claude-3-5-sonnet-20241022-v2:0")
    #expect(BedrockModel.claudeOpus3.modelId == "anthropic.claude-3-opus-20240229-v1:0")
    #expect(BedrockModel.custom("my-model-id").modelId == "my-model-id")
}

// MARK: - UIContext tests

@Test func uiContextTextDescriptionIncludesTree() {
    let ctx = UIContext(accessibilityTree: "<button id=\"login\"/>")
    let desc = ctx.textDescription()
    #expect(desc.contains("<button id=\"login\"/>"))
}

@Test func uiContextTextDescriptionEmptyWhenNoData() {
    let ctx = UIContext()
    #expect(ctx.textDescription() == "(no UI context available)")
}

// MARK: - Tool tests

@Test func tapToolThrowsWithoutIdentifierOrLabel() async throws {
    let tool = TapTool()
    let executor = MockActionExecutor()
    await #expect(throws: UIXCuteError.self) {
        _ = try await tool.execute(input: [:], executor: executor)
    }
}

@Test func tapToolExecutesWithIdentifier() async throws {
    let tool = TapTool()
    let executor = MockActionExecutor()
    let result = try await tool.execute(input: ["identifier": "login_button"], executor: executor)
    guard case .success = result else {
        Issue.record("Expected success result")
        return
    }
    #expect(executor.recordedCalls.count == 1)
}

@Test func typeTextToolRequiresText() async throws {
    let tool = TypeTextTool()
    let executor = MockActionExecutor()
    await #expect(throws: UIXCuteError.self) {
        _ = try await tool.execute(input: ["identifier": "email_field"], executor: executor)
    }
}

@Test func typeTextToolRecordsCall() async throws {
    let tool = TypeTextTool()
    let executor = MockActionExecutor()
    let result = try await tool.execute(
        input: ["text": "hello@example.com", "identifier": "email", "clearFirst": true],
        executor: executor
    )
    guard case .success = result else {
        Issue.record("Expected success result")
        return
    }
    #expect(executor.recordedCalls.count == 1)
}

@Test func terminateToolReturnTerminateResult() async throws {
    let tool = TerminateTool()
    let executor = MockActionExecutor()
    let result = try await tool.execute(
        input: ["success": true, "reason": "Login successful"],
        executor: executor
    )
    guard case .terminate(let success, let reason) = result else {
        Issue.record("Expected terminate result")
        return
    }
    #expect(success == true)
    #expect(reason == "Login successful")
}

@Test func waitForElementReturnsFoundWhenExecutorReturnsTrue() async throws {
    let tool = WaitForElementTool(defaultTimeout: 5)
    let executor = MockActionExecutor()
    executor.waitForElementResult = true
    let result = try await tool.execute(input: ["identifier": "submit_button"], executor: executor)
    guard case .success(let contents) = result,
          case .text(let msg) = contents.first else {
        Issue.record("Expected success result with text content")
        return
    }
    #expect(msg.contains("found"))
}

@Test func swipeToolThrowsOnInvalidDirection() async throws {
    let tool = SwipeTool()
    let executor = MockActionExecutor()
    await #expect(throws: UIXCuteError.self) {
        _ = try await tool.execute(input: ["direction": "diagonal"], executor: executor)
    }
}

// MARK: - screenshotFallback perception mode tests

@Test func screenshotFallback_treePresent_contentBlocksHasTextOnly() {
    // Simulates what XCUIActionExecutor produces when the accessibility tree is non-empty.
    let ctx = UIContext(accessibilityTree: "<app><button id=\"login\"/></app>", screenshotBase64: nil)
    let blocks = ctx.contentBlocks()
    #expect(blocks.count == 1)
    guard case .text(let t) = blocks[0] else {
        Issue.record("Expected a single text block")
        return
    }
    #expect(t.contains("login"))
}

@Test func screenshotFallback_treeEmpty_contentBlocksHasImageOnly() {
    // Simulates what XCUIActionExecutor produces when the tree is empty and the screenshot is used.
    let ctx = UIContext(accessibilityTree: nil, screenshotBase64: "iVBORw0KGgo=")
    let blocks = ctx.contentBlocks()
    #expect(blocks.count == 1)
    guard case .image(let b64) = blocks[0] else {
        Issue.record("Expected a single image block")
        return
    }
    #expect(b64 == "iVBORw0KGgo=")
}

@Test func screenshotFallback_configurationRoundtrip() {
    let config = UIXCuteConfiguration(perceptionMode: .screenshotFallback)
    #expect(config.perceptionMode == .screenshotFallback)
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
    // img1 in first message → replaced
    guard case .text(let placeholder) = result[0].content[1] else {
        Issue.record("Expected img1 to be replaced")
        return
    }
    #expect(placeholder == "[screenshot replaced by latest]")
    // img2 nested in tool result → kept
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
    // Text content untouched
    guard case .text(let goal) = result[0].content[0] else { Issue.record("goal text lost"); return }
    #expect(goal == "Goal")
    guard case .text(let thinking) = result[1].content[0] else { Issue.record("thinking text lost"); return }
    #expect(thinking == "thinking")
    guard case .toolUse(let id, let name, _) = result[1].content[1] else { Issue.record("toolUse lost"); return }
    #expect(id == "t1")
    #expect(name == "tap")
    // img1 replaced, img2 kept
    guard case .text = result[0].content[1] else { Issue.record("img1 not replaced"); return }
    guard case .image(let b64) = result[2].content[1] else { Issue.record("img2 not kept"); return }
    #expect(b64 == "img2")
}

// MARK: - MockActionExecutor tests

@Test func mockExecutorRecordsMultipleCalls() async throws {
    let executor = MockActionExecutor()
    try await executor.tap(identifier: "a", label: nil, elementType: nil)
    try await executor.typeText("hi", identifier: "b", label: nil, clearFirst: false)
    #expect(executor.recordedCalls.count == 2)
}
