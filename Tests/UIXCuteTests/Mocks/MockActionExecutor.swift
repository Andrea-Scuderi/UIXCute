import Foundation
@testable import UIXCute

/// A scripted executor that records calls and returns canned context snapshots.
final class MockActionExecutor: ActionExecutorProtocol, @unchecked Sendable {
    struct Call: Equatable {
        enum Kind: Equatable {
            case tap(identifier: String?, label: String?, elementType: String?)
            case typeText(String, identifier: String?, label: String?, clearFirst: Bool)
            case swipe(SwipeDirection, identifier: String?)
            case scroll(ScrollDirection, identifier: String?)
            case waitForElement(identifier: String?, label: String?, timeout: TimeInterval)
            case captureContext(PerceptionMode)
        }
        let kind: Kind
    }

    var recordedCalls: [Call] = []
    var contextResponses: [UIContext] = []
    var waitForElementResult: Bool = true
    /// When non-nil, `tap` throws this error instead of succeeding.
    var tapError: Error?
    /// When non-nil, `scroll` throws this error instead of succeeding.
    var scrollError: Error?
    private var contextIndex = 0

    func tap(identifier: String?, label: String?, elementType: String?) async throws {
        recordedCalls.append(.init(kind: .tap(identifier: identifier, label: label, elementType: elementType)))
        if let error = tapError { throw error }
    }

    func typeText(_ text: String, identifier: String?, label: String?, clearFirst: Bool) async throws {
        recordedCalls.append(.init(kind: .typeText(text, identifier: identifier, label: label, clearFirst: clearFirst)))
    }

    func swipe(direction: SwipeDirection, identifier: String?) async throws {
        recordedCalls.append(.init(kind: .swipe(direction, identifier: identifier)))
    }

    func scroll(direction: ScrollDirection, identifier: String?) async throws {
        recordedCalls.append(.init(kind: .scroll(direction, identifier: identifier)))
        if let error = scrollError { throw error }
    }

    func waitForElement(identifier: String?, label: String?, timeout: TimeInterval) async throws -> Bool {
        recordedCalls.append(.init(kind: .waitForElement(identifier: identifier, label: label, timeout: timeout)))
        return waitForElementResult
    }

    func captureContext(perceptionMode: PerceptionMode) async throws -> UIContext {
        recordedCalls.append(.init(kind: .captureContext(perceptionMode)))
        if contextIndex < contextResponses.count {
            defer { contextIndex += 1 }
            return contextResponses[contextIndex]
        }
        return UIContext(accessibilityTree: "<app><button id=\"done\" label=\"Done\"/></app>")
    }
}
