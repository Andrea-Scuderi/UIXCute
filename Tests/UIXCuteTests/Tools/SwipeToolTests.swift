import Testing
@testable import UIXCute

@Test func swipeToolThrowsOnInvalidDirection() async throws {
    let tool = SwipeTool()
    let executor = MockActionExecutor()
    await #expect(throws: UIXCuteError.self) {
        _ = try await tool.execute(input: ["direction": "diagonal"], executor: executor)
    }
}
