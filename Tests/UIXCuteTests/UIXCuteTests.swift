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
    guard case .success(let msg) = result else {
        Issue.record("Expected success result")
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

// MARK: - MockActionExecutor tests

@Test func mockExecutorRecordsMultipleCalls() async throws {
    let executor = MockActionExecutor()
    try await executor.tap(identifier: "a", label: nil, elementType: nil)
    try await executor.typeText("hi", identifier: "b", label: nil, clearFirst: false)
    #expect(executor.recordedCalls.count == 2)
}
