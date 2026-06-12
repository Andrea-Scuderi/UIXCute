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

@Test func terminateTool_successAsStringTrue_coercedToBool() async throws {
    let tool = TerminateTool()
    let executor = MockActionExecutor()
    let result = try await tool.execute(input: ["success": "true", "reason": "done"], executor: executor)
    guard case .terminate(let success, _) = result else { Issue.record("Expected terminate"); return }
    #expect(success == true)
}

@Test func terminateTool_successAsStringFalse_coercedToBool() async throws {
    let tool = TerminateTool()
    let executor = MockActionExecutor()
    let result = try await tool.execute(input: ["success": "false", "reason": "fail"], executor: executor)
    guard case .terminate(let success, _) = result else { Issue.record("Expected terminate"); return }
    #expect(success == false)
}

@Test func terminateTool_missingReason_defaultsToPlaceholder() async throws {
    let tool = TerminateTool()
    let executor = MockActionExecutor()
    let result = try await tool.execute(input: ["success": true], executor: executor)
    guard case .terminate(_, let reason) = result else { Issue.record("Expected terminate"); return }
    #expect(reason == "(no reason provided)")
}
