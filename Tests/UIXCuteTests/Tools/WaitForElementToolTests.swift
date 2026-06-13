import Testing
@testable import UIXCute

@Test func waitForElement_timeoutAsNumericString_accepted() async throws {
    let tool = WaitForElementTool(defaultTimeout: 5)
    let executor = MockActionExecutor()
    executor.waitForElementResult = true
    _ = try await tool.execute(input: ["identifier": "btn", "timeout": "10"], executor: executor)
    guard case .waitForElement(_, _, let timeout) = executor.recordedCalls.last?.kind else {
        Issue.record("Expected waitForElement call")
        return
    }
    #expect(timeout == 10.0)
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
