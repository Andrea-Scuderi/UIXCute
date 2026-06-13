import Testing
@testable import UIXCute

@Test func scrollToolThrowsOnInvalidDirection() async throws {
    let tool = ScrollTool()
    let executor = MockActionExecutor()
    await #expect(throws: UIXCuteError.self) {
        _ = try await tool.execute(input: ["direction": "diagonal"], executor: executor)
    }
}

@Test func scrollToolWithoutIdentifierSwipesScreen() async throws {
    let tool = ScrollTool()
    let executor = MockActionExecutor()
    _ = try await tool.execute(input: ["direction": "down"], executor: executor)
    #expect(executor.recordedCalls == [.init(kind: .swipe(.down, identifier: nil))])
}

@Test func scrollToolWithIdentifierScrollsContainer() async throws {
    let tool = ScrollTool()
    let executor = MockActionExecutor()
    _ = try await tool.execute(input: ["direction": "up", "identifier": "list"], executor: executor)
    #expect(executor.recordedCalls == [.init(kind: .scroll(.up, identifier: "list"))])
}

@Test func scrollTool_uppercaseDirection_accepted() async throws {
    let tool = ScrollTool()
    let executor = MockActionExecutor()
    _ = try await tool.execute(input: ["direction": "Down"], executor: executor)
    #expect(executor.recordedCalls == [.init(kind: .swipe(.down, identifier: nil))])
}

@Test func scrollTool_allCapsDirection_accepted() async throws {
    let tool = ScrollTool()
    let executor = MockActionExecutor()
    _ = try await tool.execute(input: ["direction": "UP"], executor: executor)
    #expect(executor.recordedCalls == [.init(kind: .swipe(.up, identifier: nil))])
}

@Test func scrollTool_unknownIdentifier_propagatesXcuiError() async throws {
    // When the executor throws xcuiError (element not found) for a named container,
    // ScrollTool must propagate it so AgentLoop can convert it to a corrective message.
    // Before the fix, XCUIActionExecutor silently fell back to app.scrollViews.firstMatch.
    let tool = ScrollTool()
    let executor = MockActionExecutor()
    executor.scrollError = UIXCuteError.xcuiError(
        underlying: XCUIError.elementNotFound(identifier: "nonexistentList", label: nil)
    )
    await #expect(throws: UIXCuteError.self) {
        _ = try await tool.execute(input: ["direction": "down", "identifier": "nonexistentList"], executor: executor)
    }
}
