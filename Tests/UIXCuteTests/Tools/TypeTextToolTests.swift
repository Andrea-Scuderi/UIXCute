import Testing
@testable import UIXCute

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
