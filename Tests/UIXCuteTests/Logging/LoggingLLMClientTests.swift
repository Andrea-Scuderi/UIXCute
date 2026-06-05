import Testing
import Foundation
@testable import UIXCute

// MARK: - Test doubles

private final class FixedResponseClient: LLMClientProtocol, @unchecked Sendable {
    let response: AgentTurnResult
    init(response: AgentTurnResult) { self.response = response }
    func converse(system: String, messages: [ConversationMessage],
                  tools: [ToolDefinition]) async throws -> AgentTurnResult { response }
}

private final class ThrowingClient: LLMClientProtocol, @unchecked Sendable {
    func converse(system: String, messages: [ConversationMessage],
                  tools: [ToolDefinition]) async throws -> AgentTurnResult {
        throw URLError(.badServerResponse)
    }
}

private func makeURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".jsonl")
}

private func endTurnResult() -> AgentTurnResult {
    AgentTurnResult(content: [.text("ok")], toolCalls: [], stopReason: .endTurn)
}

// MARK: - Tests

@Suite(.serialized)
struct LoggingLLMClientTests {

    @Test func writesOneLinePerCall() async throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let logger = try LoggingLLMClient(wrapping: FixedResponseClient(response: endTurnResult()),
                                          logFileURL: url)
        _ = try await logger.converse(system: "sys", messages: [], tools: [])

        let lines = try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true)
        #expect(lines.count == 1)
    }

    @Test func lineIsValidJSONWithRequiredKeys() async throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let logger = try LoggingLLMClient(wrapping: FixedResponseClient(response: endTurnResult()),
                                          logFileURL: url)
        _ = try await logger.converse(system: "system text", messages: [], tools: [])

        let raw = try Data(contentsOf: url)
        let lineData = Data(raw.split(separator: UInt8(ascii: "\n"))[0])
        let dict = try #require(try JSONSerialization.jsonObject(with: lineData) as? [String: Any])

        #expect(dict["timestamp"] != nil)
        #expect(dict["durationMs"] != nil)
        #expect((dict["system"] as? String) == "system text")
        #expect(dict["messages"] != nil)
        #expect(dict["tools"] != nil)
        #expect(dict["response"] != nil)
    }

    @Test func multipleCallsAccumulate() async throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let logger = try LoggingLLMClient(wrapping: FixedResponseClient(response: endTurnResult()),
                                          logFileURL: url)
        for _ in 0..<3 {
            _ = try await logger.converse(system: "s", messages: [], tools: [])
        }

        let lines = try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true)
        #expect(lines.count == 3)
    }

    @Test func imageBlocksAreTruncated() async throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let largeB64 = String(repeating: "A", count: 1000)
        let msg = ConversationMessage(role: .user, content: [.image(base64: largeB64)])
        let logger = try LoggingLLMClient(wrapping: FixedResponseClient(response: endTurnResult()),
                                          logFileURL: url)
        _ = try await logger.converse(system: "s", messages: [msg], tools: [])

        let raw = try String(contentsOf: url, encoding: .utf8)
        #expect(raw.contains("<image: base64,"))
        #expect(!raw.contains(largeB64))
    }

    @Test func errorsAreLoggedAndRethrown() async throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let logger = try LoggingLLMClient(wrapping: ThrowingClient(), logFileURL: url)

        await #expect(throws: URLError.self) {
            _ = try await logger.converse(system: "s", messages: [], tools: [])
        }

        let raw = try Data(contentsOf: url)
        let lineData = Data(raw.split(separator: UInt8(ascii: "\n"))[0])
        let dict = try #require(try JSONSerialization.jsonObject(with: lineData) as? [String: Any])
        #expect(dict["error"] != nil)
        #expect(dict["response"] == nil)
    }

    @Test func appendsToExistingFile() async throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }

        try "{\"seed\":true}\n".write(to: url, atomically: true, encoding: .utf8)

        let logger = try LoggingLLMClient(wrapping: FixedResponseClient(response: endTurnResult()),
                                          logFileURL: url)
        _ = try await logger.converse(system: "s", messages: [], tools: [])

        let lines = try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true)
        #expect(lines.count == 2)
    }
}
