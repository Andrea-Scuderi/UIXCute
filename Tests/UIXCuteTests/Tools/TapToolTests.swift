import Testing
@testable import UIXCute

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
