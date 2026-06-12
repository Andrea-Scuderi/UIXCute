import Foundation

public final class OllamaAgentClient: LLMClientProtocol {
    private let baseURL: URL
    private let model: String
    private let options: OllamaOptions
    private let session: URLSession

    public init(
        baseURL: URL = URL(string: "http://127.0.0.1:11434")!,
        model: String,
        options: OllamaOptions = OllamaOptions(),
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.model = model
        self.options = options
        self.session = session
    }

    public func converse(
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition]
    ) async throws -> AgentTurnResult {
        let url = baseURL.appendingPathComponent("api/chat")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = OllamaChatRequest(
            model: model,
            messages: ollamaMessages(system: system, messages: messages),
            tools: tools.map(OllamaTool.init),
            stream: false,
            options: OllamaRequestOptions(numCtx: options.numCtx, temperature: options.temperature),
            keepAlive: options.keepAlive
        )
        request.httpBody = try JSONEncoder().encode(body)

        do {
            let (data, response) = try await session.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            let bodyString = String(data: data, encoding: .utf8) ?? "(unreadable)"

            // Check for "does not support tools" before any status/decode branch — some Ollama
            // versions return HTTP 200 with {"error": "model X does not support tools"} instead
            // of a 4xx, so the check must happen regardless of status code.
            if bodyString.contains("does not support tools") {
                throw UIXCuteError.llmError(underlying: OllamaClientError.toolsNotSupported(model: model))
            }

            guard (200..<300).contains(statusCode) else {
                throw UIXCuteError.llmError(underlying: OllamaClientError.httpError(statusCode: statusCode, body: bodyString))
            }

            let decoded = try JSONDecoder().decode(OllamaChatResponse.self, from: data)
            return parseResponse(decoded)
        } catch let e as UIXCuteError {
            throw e
        } catch {
            throw UIXCuteError.llmError(underlying: error)
        }
    }
}

// MARK: - Message translation

private func ollamaMessages(system: String, messages: [ConversationMessage]) -> [OllamaMessage] {
    var result: [OllamaMessage] = [OllamaMessage(role: "system", content: system)]
    for msg in messages {
        switch msg.role {
        case .assistant:
            var textParts: [String] = []
            var toolCalls: [OllamaOutboundToolCall] = []
            for block in msg.content {
                switch block {
                case .text(let t) where !t.isEmpty:
                    textParts.append(t)
                case .toolUse(let id, let name, let input):
                    toolCalls.append(OllamaOutboundToolCall(
                        function: OllamaOutboundToolCall.Function(
                            name: name,
                            arguments: JSONValue.from(input)
                        )
                    ))
                    _ = id
                default:
                    break
                }
            }
            result.append(OllamaMessage(
                role: "assistant",
                content: textParts.joined(separator: "\n"),
                toolCalls: toolCalls.isEmpty ? nil : toolCalls
            ))

        case .user:
            var textParts: [String] = []
            var images: [String] = []
            var toolMessages: [OllamaMessage] = []
            var toolResultImages: [String] = []
            for block in msg.content {
                switch block {
                case .text(let t) where !t.isEmpty:
                    textParts.append(t)
                case .image(let b64):
                    images.append(b64)
                case .toolResult(let id, let content, _):
                    let text = content.compactMap {
                        if case .text(let t) = $0 { return t } else { return nil }
                    }.joined(separator: "\n")
                    toolMessages.append(OllamaMessage(
                        role: "tool",
                        content: text,
                        toolCallId: id
                    ))
                    toolResultImages.append(contentsOf: content.compactMap {
                        if case .image(let b64) = $0 { return b64 } else { return nil }
                    })
                default:
                    break
                }
            }
            if !textParts.isEmpty || !images.isEmpty {
                result.append(OllamaMessage(
                    role: "user",
                    content: textParts.joined(separator: "\n"),
                    images: images.isEmpty ? nil : images
                ))
            }
            result.append(contentsOf: toolMessages)
            if !toolResultImages.isEmpty {
                result.append(OllamaMessage(role: "user", content: "", images: toolResultImages))
            }
        }
    }
    return result
}

// MARK: - Response parsing

private func parseResponse(_ response: OllamaChatResponse) -> AgentTurnResult {
    var content: [MessageContent] = []
    var toolCalls: [ToolCall] = []

    if let text = response.message.content, !text.isEmpty {
        content.append(.text(text))
    }

    for call in response.message.toolCalls ?? [] {
        let id = UUID().uuidString
        let inputDict = call.function.arguments?.toDictionary() ?? [:]
        toolCalls.append(ToolCall(id: id, name: call.function.name, input: inputDict))
        content.append(.toolUse(id: id, name: call.function.name, input: inputDict))
    }

    let stopReason: AgentStopReason
    switch response.doneReason {
    case "tool_calls": stopReason = .toolUse
    case "stop":       stopReason = .endTurn
    default:           stopReason = response.message.toolCalls?.isEmpty == false ? .toolUse : .other
    }

    let tokenUsage: TokenUsage? = response.promptEvalCount.flatMap { input in
        response.evalCount.map { output in TokenUsage(inputTokens: input, outputTokens: output) }
    }

    return AgentTurnResult(content: content, toolCalls: toolCalls, stopReason: stopReason, tokenUsage: tokenUsage)
}

// MARK: - Codable request types

private struct OllamaRequestOptions: Encodable {
    let numCtx: Int
    let temperature: Double

    enum CodingKeys: String, CodingKey {
        case numCtx = "num_ctx"
        case temperature
    }
}

private struct OllamaChatRequest: Encodable {
    let model: String
    let messages: [OllamaMessage]
    let tools: [OllamaTool]
    let stream: Bool
    let options: OllamaRequestOptions
    let keepAlive: String

    enum CodingKeys: String, CodingKey {
        case model, messages, tools, stream, options
        case keepAlive = "keep_alive"
    }
}

private struct OllamaMessage: Encodable {
    let role: String
    var content: String = ""
    var images: [String]? = nil
    var toolCalls: [OllamaOutboundToolCall]? = nil
    var toolCallId: String? = nil

    enum CodingKeys: String, CodingKey {
        case role, content, images
        case toolCalls = "tool_calls"
        case toolCallId = "tool_call_id"
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(role, forKey: .role)
        try c.encode(content, forKey: .content)
        if let images { try c.encode(images, forKey: .images) }
        if let toolCalls { try c.encode(toolCalls, forKey: .toolCalls) }
        if let toolCallId { try c.encode(toolCallId, forKey: .toolCallId) }
    }
}

private struct OllamaOutboundToolCall: Encodable {
    struct Function: Encodable {
        let name: String
        let arguments: JSONValue
    }
    let function: Function
}

private struct OllamaTool: Encodable {
    struct Function: Encodable {
        let name: String
        let description: String
        let parameters: JSONValue
    }
    let type: String = "function"
    let function: Function

    init(from definition: ToolDefinition) {
        self.function = Function(
            name: definition.name,
            description: definition.description,
            parameters: JSONValue.from(definition.inputSchema)
        )
    }
}

// MARK: - Codable response types

private struct OllamaChatResponse: Decodable {
    let message: Message
    let doneReason: String?
    let promptEvalCount: Int?
    let evalCount: Int?

    struct Message: Decodable {
        let role: String
        let content: String?
        let toolCalls: [ToolCallResponse]?

        enum CodingKeys: String, CodingKey {
            case role, content
            case toolCalls = "tool_calls"
        }
    }

    struct ToolCallResponse: Decodable {
        let function: Function

        struct Function: Decodable {
            let name: String
            let arguments: JSONValue?
        }
    }

    enum CodingKeys: String, CodingKey {
        case message
        case doneReason = "done_reason"
        case promptEvalCount = "prompt_eval_count"
        case evalCount = "eval_count"
    }
}

// MARK: - JSONValue bridge (Any <-> Codable)

indirect enum JSONValue: Codable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Bool.self)   { self = .bool(v);   return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        if c.decodeNil() { self = .null; return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value")
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v):  try c.encode(v)
        case .number(let v):  try c.encode(v)
        case .bool(let v):    try c.encode(v)
        case .null:           try c.encodeNil()
        case .array(let v):   try c.encode(v)
        case .object(let v):  try c.encode(v)
        }
    }

    static func from(_ value: Any) -> JSONValue {
        switch value {
        case let b as Bool:           return .bool(b)
        case let i as Int:            return .number(Double(i))
        case let d as Double:         return .number(d)
        case let s as String:         return .string(s)
        case let arr as [Any]:        return .array(arr.map { from($0) })
        case let dict as [String: Any]:
            return .object(dict.mapValues { from($0) })
        default:                      return .null
        }
    }

    func toAny() -> Any {
        switch self {
        case .string(let v):  return v
        case .number(let v):  return v
        case .bool(let v):    return v
        case .null:           return NSNull()
        case .array(let v):   return v.map { $0.toAny() }
        case .object(let v):
            var result: [String: Any] = [:]
            for (k, val) in v { result[k] = val.toAny() }
            return result
        }
    }

    func toDictionary() -> [String: Any] {
        guard case .object(let obj) = self else { return [:] }
        var result: [String: Any] = [:]
        for (k, v) in obj { result[k] = v.toAny() }
        return result
    }
}
