import Testing
@testable import UIXCute

@Test func mockExecutorRecordsMultipleCalls() async throws {
    let executor = MockActionExecutor()
    try await executor.tap(identifier: "a", label: nil, elementType: nil)
    try await executor.typeText("hi", identifier: "b", label: nil, clearFirst: false)
    #expect(executor.recordedCalls.count == 2)
}
