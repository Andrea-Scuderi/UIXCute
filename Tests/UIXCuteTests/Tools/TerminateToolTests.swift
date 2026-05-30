import Testing
@testable import UIXCute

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
