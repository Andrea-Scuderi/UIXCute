import Testing
import Foundation
@testable import UIXCute

// MARK: - MockURLProtocol

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requestHandler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var lastRequestBody: Data?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // URLSession converts httpBody to httpBodyStream when routing via URLProtocol
        if let body = request.httpBody {
            MockURLProtocol.lastRequestBody = body
        } else if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            let bufferSize = 1024
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
            while stream.hasBytesAvailable {
                let read = stream.read(buffer, maxLength: bufferSize)
                if read > 0 { data.append(buffer, count: read) }
            }
            buffer.deallocate()
            stream.close()
            MockURLProtocol.lastRequestBody = data
        }
        guard let handler = MockURLProtocol.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

// MARK: - Helpers

private func makeClient(model: String = "llama3.2") -> OllamaAgentClient {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockURLProtocol.self]
    let session = URLSession(configuration: config)
    return OllamaAgentClient(config: OllamaConfig(model: model), session: session)
}

private func respond(with body: String, statusCode: Int = 200) {
    MockURLProtocol.lastRequestBody = nil
    MockURLProtocol.requestHandler = { _ in
        let response = HTTPURLResponse(
            url: URL(string: "http://localhost:11434/api/chat")!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (response, Data(body.utf8))
    }
}

private func capturedMessages() -> [[String: Any]] {
    guard let data = MockURLProtocol.lastRequestBody,
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let msgs = json["messages"] as? [[String: Any]] else { return [] }
    return msgs
}

private func capturedTools() -> [[String: Any]] {
    guard let data = MockURLProtocol.lastRequestBody,
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let tools = json["tools"] as? [[String: Any]] else { return [] }
    return tools
}

// MARK: - All tests in one serialized suite (global mock state)

@Suite("OllamaAgentClient", .serialized)
struct OllamaAgentClientTests {

    // MARK: Request encoding

    @Test("System prompt appears as first message with role system")
    func systemPromptIsFirstMessage() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        _ = try await client.converse(system: "You are an expert.", messages: [], tools: [])

        let messages = capturedMessages()
        #expect(messages.first?["role"] as? String == "system")
        #expect(messages.first?["content"] as? String == "You are an expert.")
    }

    @Test("User text message encodes correctly")
    func userTextMessageEncodesCorrectly() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        let userMsg = ConversationMessage(role: .user, content: [.text("hello")])
        _ = try await client.converse(system: "sys", messages: [userMsg], tools: [])

        let userOllama = capturedMessages().first { $0["role"] as? String == "user" }
        #expect(userOllama?["content"] as? String == "hello")
        #expect(userOllama?["images"] == nil)
    }

    @Test("Image block is added to images array")
    func imageBlockAddsToImagesArray() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        let userMsg = ConversationMessage(role: .user, content: [.text("look"), .image(base64: "abc==")])
        _ = try await client.converse(system: "sys", messages: [userMsg], tools: [])

        let userOllama = capturedMessages().first { $0["role"] as? String == "user" }
        let images = userOllama?["images"] as? [String]
        #expect(images == ["abc=="])
        #expect(userOllama?["content"] as? String == "look")
    }

    @Test("Tool result blocks expand to separate tool messages")
    func toolResultBlocksExpandToSeparateMessages() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        let toolResultMsg = ConversationMessage(role: .user, content: [
            .toolResult(id: "id1", content: [.text("ok")], isError: false),
            .toolResult(id: "id2", content: [.text("fail")], isError: true),
        ])
        _ = try await client.converse(system: "sys", messages: [toolResultMsg], tools: [])

        let toolMessages = capturedMessages().filter { $0["role"] as? String == "tool" }
        #expect(toolMessages.count == 2)
        #expect(toolMessages[0]["tool_call_id"] as? String == "id1")
        #expect(toolMessages[1]["tool_call_id"] as? String == "id2")
        #expect(toolMessages[0]["content"] as? String == "ok")
        #expect(toolMessages[1]["content"] as? String == "fail")
    }

    @Test("Tool result with image block emits follow-up user message with images")
    func toolResultWithImageEmitsFollowUpUserMessage() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        let msg = ConversationMessage(role: .user, content: [
            .toolResult(id: "id1", content: [.text("ok"), .image(base64: "img==")], isError: false),
        ])
        _ = try await client.converse(system: "sys", messages: [msg], tools: [])

        let messages = capturedMessages()
        let toolMsg = try #require(messages.first { $0["role"] as? String == "tool" })
        #expect(toolMsg["content"] as? String == "ok")
        #expect(toolMsg["images"] == nil)

        let toolIdx = try #require(messages.firstIndex { $0["role"] as? String == "tool" })
        let followUp = try #require(messages.dropFirst(toolIdx + 1).first { $0["role"] as? String == "user" })
        #expect((followUp["images"] as? [String]) == ["img=="])
    }

    @Test("Assistant with tool use encodes tool_calls array")
    func assistantToolUseEncodesToolCalls() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        let assistantMsg = ConversationMessage(role: .assistant, content: [
            .toolUse(id: "t1", name: "tap", input: ["label": "Login"]),
        ])
        _ = try await client.converse(system: "sys", messages: [assistantMsg], tools: [])

        let assistantOllama = capturedMessages().first { $0["role"] as? String == "assistant" }
        let toolCalls = assistantOllama?["tool_calls"] as? [[String: Any]]
        let fn = toolCalls?.first?["function"] as? [String: Any]
        #expect(fn?["name"] as? String == "tap")
        let args = fn?["arguments"] as? [String: Any]
        #expect(args?["label"] as? String == "Login")
    }

    @Test("Tools encoded as function type objects")
    func toolsEncodedAsFunctionType() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        let tool = ToolDefinition(
            name: "tap",
            description: "Tap element",
            inputSchema: ["type": "object", "properties": [:] as [String: Any]]
        )
        _ = try await client.converse(system: "sys", messages: [], tools: [tool])

        let tools = capturedTools()
        #expect(tools.first?["type"] as? String == "function")
        let fn = tools.first?["function"] as? [String: Any]
        #expect(fn?["name"] as? String == "tap")
        #expect(fn?["description"] as? String == "Tap element")
    }

    // MARK: Response parsing

    @Test("done_reason stop maps to endTurn stop reason")
    func stopReasonMapsToEndTurn() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"done"},"done_reason":"stop"}"#)

        let result = try await client.converse(system: "sys", messages: [], tools: [])
        #expect(result.stopReason == .endTurn)
        #expect(result.toolCalls.isEmpty)
        let textContent = result.content.compactMap { if case .text(let t) = $0 { t } else { nil } }
        #expect(textContent == ["done"])
    }

    @Test("done_reason tool_calls maps to toolUse stop reason")
    func toolCallsReasonMapsToToolUse() async throws {
        let client = makeClient()
        respond(with: """
        {"message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"tap","arguments":{"label":"Login"}}}]},"done_reason":"tool_calls"}
        """)

        let result = try await client.converse(system: "sys", messages: [], tools: [])
        #expect(result.stopReason == .toolUse)
        #expect(result.toolCalls.count == 1)
        #expect(result.toolCalls[0].name == "tap")
        #expect(result.toolCalls[0].input["label"] as? String == "Login")
    }

    @Test("Tool call ID is consistent between ToolCall and toolUse content block")
    func toolCallIdConsistency() async throws {
        let client = makeClient()
        respond(with: """
        {"message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"tap","arguments":{"label":"OK"}}}]},"done_reason":"tool_calls"}
        """)

        let result = try await client.converse(system: "sys", messages: [], tools: [])
        let toolCall = try #require(result.toolCalls.first)
        var blockId: String? = nil
        for block in result.content {
            if case .toolUse(let id, _, _) = block { blockId = id }
        }
        #expect(toolCall.id == blockId)
    }

    @Test("Empty content string does not add a text block")
    func emptyContentStringAddsNoTextBlock() async throws {
        let client = makeClient()
        respond(with: """
        {"message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"tap","arguments":{}}}]},"done_reason":"tool_calls"}
        """)

        let result = try await client.converse(system: "sys", messages: [], tools: [])
        let textBlocks = result.content.filter { if case .text = $0 { true } else { false } }
        #expect(textBlocks.isEmpty)
    }

    // MARK: Error handling

    @Test("HTTP 500 throws llmError")
    func http500ThrowsLlmError() async throws {
        let client = makeClient()
        respond(with: "{}", statusCode: 500)

        await #expect(throws: UIXCuteError.self) {
            _ = try await client.converse(system: "sys", messages: [], tools: [])
        }
    }

    @Test("Malformed JSON throws llmError")
    func malformedJsonThrowsLlmError() async throws {
        let client = makeClient()
        respond(with: "not json", statusCode: 200)

        await #expect(throws: UIXCuteError.self) {
            _ = try await client.converse(system: "sys", messages: [], tools: [])
        }
    }

    @Test("toolsNotSupported body on HTTP 4xx throws toolsNotSupported")
    func toolsNotSupportedBodyOn4xxThrows() async throws {
        let client = makeClient(model: "llama3.2")
        respond(with: #"{"error":"model 'llama3.2' does not support tools"}"#, statusCode: 400)

        do {
            _ = try await client.converse(system: "sys", messages: [], tools: [])
            Issue.record("Expected throw")
        } catch UIXCuteError.llmError(let underlying) {
            #expect(underlying is OllamaClientError)
            if case .toolsNotSupported = underlying as? OllamaClientError { } else {
                Issue.record("Expected toolsNotSupported, got \(underlying)")
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @Test("toolsNotSupported body on HTTP 200 throws toolsNotSupported")
    func toolsNotSupportedBodyOn200Throws() async throws {
        // Some Ollama versions return 200 with {"error": "model X does not support tools"}
        // instead of a 4xx. The fix ensures this path also raises toolsNotSupported.
        let client = makeClient(model: "llama3.2")
        respond(with: #"{"error":"model 'llama3.2' does not support tools"}"#, statusCode: 200)

        do {
            _ = try await client.converse(system: "sys", messages: [], tools: [])
            Issue.record("Expected throw")
        } catch UIXCuteError.llmError(let underlying) {
            #expect(underlying is OllamaClientError)
            if case .toolsNotSupported = underlying as? OllamaClientError { } else {
                Issue.record("Expected toolsNotSupported, got \(underlying)")
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    // MARK: Request options

    @Test("Default options encode num_ctx=16384 and temperature=0")
    func defaultOptionsEncodeCorrectly() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        _ = try await client.converse(system: "sys", messages: [], tools: [])

        let data = try #require(MockURLProtocol.lastRequestBody)
        let json = try #require(try? JSONSerialization.jsonObject(with: data) as? [String: Any])
        let options = try #require(json["options"] as? [String: Any])
        #expect(options["num_ctx"] as? Int == 16384)
        #expect(options["temperature"] as? Double == 0)
        #expect(json["keep_alive"] as? String == "10m")
        #expect(json["stream"] as? Bool == false)
    }

    @Test("Custom options are forwarded to the request body")
    func customOptionsAreForwarded() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let customOptions = OllamaConfig(model: "llama3.2", numCtx: 8192, temperature: 0.2, keepAlive: "5m")
        let client = OllamaAgentClient(config: customOptions, session: session)
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        _ = try await client.converse(system: "sys", messages: [], tools: [])

        let data = try #require(MockURLProtocol.lastRequestBody)
        let json = try #require(try? JSONSerialization.jsonObject(with: data) as? [String: Any])
        let options = try #require(json["options"] as? [String: Any])
        #expect(options["num_ctx"] as? Int == 8192)
        #expect(options["temperature"] as? Double == 0.2)
        #expect(json["keep_alive"] as? String == "5m")
    }

    // MARK: Token usage

    @Test("Response with token counts populates tokenUsage")
    func tokenCountsPopulateTokenUsage() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop","prompt_eval_count":512,"eval_count":64}"#)

        let result = try await client.converse(system: "sys", messages: [], tools: [])
        let usage = try #require(result.tokenUsage)
        #expect(usage.inputTokens == 512)
        #expect(usage.outputTokens == 64)
    }

    @Test("Response without token counts leaves tokenUsage nil")
    func missingTokenCountsLeaveTokenUsageNil() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop"}"#)

        let result = try await client.converse(system: "sys", messages: [], tools: [])
        #expect(result.tokenUsage == nil)
    }

    @Test("Partial token counts (only prompt_eval_count) leave tokenUsage nil")
    func partialTokenCountsLeaveTokenUsageNil() async throws {
        let client = makeClient()
        respond(with: #"{"message":{"role":"assistant","content":"ok"},"done_reason":"stop","prompt_eval_count":128}"#)

        let result = try await client.converse(system: "sys", messages: [], tools: [])
        #expect(result.tokenUsage == nil)
    }

    @Test("AgentExecutionReport accumulates token usage across turns")
    func executionReportAccumulatesTokenUsage() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let ollamaClient = OllamaAgentClient(config: OllamaConfig(model: "llama3.2"), session: session)

        final class Counter: @unchecked Sendable { var value = 0 }
        let counter = Counter()
        MockURLProtocol.requestHandler = { _ in
            defer { counter.value += 1 }
            let turnIndex = counter.value
            let body: String
            if turnIndex == 0 {
                body = #"{"message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"tap","arguments":{"label":"OK"}}}]},"done_reason":"tool_calls","prompt_eval_count":300,"eval_count":20}"#
            } else {
                body = #"{"message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"terminate","arguments":{"success":true,"reason":"done"}}}]},"done_reason":"tool_calls","prompt_eval_count":400,"eval_count":10}"#
            }
            let response = HTTPURLResponse(
                url: URL(string: "http://localhost:11434/api/chat")!,
                statusCode: 200, httpVersion: nil, headerFields: nil
            )!
            return (response, Data(body.utf8))
        }

        let executor = MockActionExecutor()
        let configuration = UIXCuteConfiguration(maxSteps: 5)
        let loop = AgentLoop(client: ollamaClient, executor: executor, configuration: configuration)

        let report = try await loop.run(goal: "Tap OK")
        let usage = try #require(report.totalTokenUsage)
        #expect(usage.inputTokens == 700)
        #expect(usage.outputTokens == 30)
    }

    // MARK: Integration with AgentLoop

    @Test("AgentLoop with OllamaAgentClient terminates successfully")
    func agentLoopWithOllamaTerminates() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let ollamaClient = OllamaAgentClient(config: OllamaConfig(model: "llama3.2"), session: session)

        respond(with: """
        {"message":{"role":"assistant","content":"","tool_calls":[{"function":{"name":"terminate","arguments":{"success":true,"reason":"done"}}}]},"done_reason":"tool_calls"}
        """)

        let executor = MockActionExecutor()
        let configuration = UIXCuteConfiguration(maxSteps: 5)
        let loop = AgentLoop(client: ollamaClient, executor: executor, configuration: configuration)

        let report = try await loop.run(goal: "Complete the task")
        guard case .success = report.outcome else {
            Issue.record("Expected success outcome, got \(report.outcome)")
            return
        }
        #expect(report.steps.contains { $0.toolName == "terminate" })
    }
}

// MARK: - JSONValue decoding

@Suite struct JSONValueDecodingTests {
    private func decode(_ json: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    }

    @Test func integer1DecodesAsNumber() throws {
        // Before the fix, `1` decoded as .bool(true) because Bool was tried first.
        guard case .number(let v) = try decode("1") else {
            Issue.record("Expected .number, got something else")
            return
        }
        #expect(v == 1.0)
    }

    @Test func integer0DecodesAsNumber() throws {
        guard case .number(let v) = try decode("0") else {
            Issue.record("Expected .number, got something else")
            return
        }
        #expect(v == 0.0)
    }

    @Test func trueLiteralDecodesAsBool() throws {
        guard case .bool(let v) = try decode("true") else {
            Issue.record("Expected .bool, got something else")
            return
        }
        #expect(v == true)
    }

    @Test func falseLiteralDecodesAsBool() throws {
        guard case .bool(let v) = try decode("false") else {
            Issue.record("Expected .bool, got something else")
            return
        }
        #expect(v == false)
    }
}
