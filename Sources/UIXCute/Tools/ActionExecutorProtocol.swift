import Foundation

/// Abstraction over XCUIAutomation so that the agent loop and tools are testable without XCTest.
public protocol ActionExecutorProtocol: Sendable {
    func tap(identifier: String?, label: String?, elementType: String?) async throws
    func typeText(_ text: String, identifier: String?, label: String?, clearFirst: Bool) async throws
    func swipe(direction: SwipeDirection, identifier: String?) async throws
    func scroll(direction: ScrollDirection, identifier: String?) async throws
    func waitForElement(identifier: String?, label: String?, timeout: TimeInterval) async throws -> Bool
    func captureContext(perceptionMode: PerceptionMode) async throws -> UIContext
}

public enum SwipeDirection: String, Sendable {
    case up, down, left, right
}

public enum ScrollDirection: String, Sendable {
    case up, down, left, right
}
