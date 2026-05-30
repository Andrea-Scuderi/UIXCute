import Foundation
import SotoBedrockRuntime
import SotoCore

/// Wraps SotoBedrockRuntime's Converse API.
/// Note: `BedrockRuntime.ConverseResponse` is the soto response type;
/// `AgentTurnResult` is UIXCute's internal response wrapper.
public final class BedrockAgentClient: Sendable {
    private let bedrock: BedrockRuntime
    private let awsClient: AWSClient
    private let modelId: String

    public init(modelId: String? = nil, region: String?) {
        let resolvedRegion = region
            ?? ProcessInfo.processInfo.environment["AWS_REGION"]
            ?? "us-east-1"
        let awsRegion = Region(rawValue: resolvedRegion)
        let resolvedApiKey = ProcessInfo.processInfo.environment["BEDROCK_API_KEY"]
        let client: AWSClient
        if let key = resolvedApiKey {
            client = AWSClient(
                credentialProvider: .empty,
                retryPolicy: .exponential(),
                middleware: AWSEditHeadersMiddleware(
                    .replace(name: "Authorization", value: "Bearer \(key)")
                )
            )
        } else {
            client = AWSClient(credentialProvider: .default)
        }
        self.awsClient = client
        self.bedrock = BedrockRuntime(client: client, region: awsRegion)
        self.modelId = modelId
            ?? ProcessInfo.processInfo.environment["BEDROCK_MODEL_ID"]
            ?? "us.anthropic.claude-haiku-4-5-20251001-v1:0"
    }

    deinit {
        try? awsClient.syncShutdown()
    }

    /// Send conversation history + tool definitions to Bedrock and return the parsed result.
    public func converse(
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition]
    ) async throws -> AgentTurnResult {
        let bedrockMessages = messages.map(\.toBedrockMessage)
        let systemBlocks: [BedrockRuntime.SystemContentBlock] = [.text(system)]
        let toolConfig = buildToolConfig(from: tools)

        let input = BedrockRuntime.ConverseRequest(
            messages: bedrockMessages,
            modelId: modelId,
            system: systemBlocks,
            toolConfig: toolConfig
        )

        do {
            let output = try await bedrock.converse(input)
            return try parseResponse(output)
        } catch let e as UIXCuteError {
            throw e
        } catch {
            throw UIXCuteError.bedrockError(underlying: error)
        }
    }

    // MARK: - Private helpers

    private func buildToolConfig(from tools: [ToolDefinition]) -> BedrockRuntime.ToolConfiguration {
        let bedrockTools: [BedrockRuntime.Tool] = tools.compactMap { tool in
            guard let awsDoc = anyToAWSDocument(tool.inputSchema) else { return nil }
            let schema = BedrockRuntime.ToolInputSchema(json: awsDoc)
            let spec = BedrockRuntime.ToolSpecification(
                description: tool.description,
                inputSchema: schema,
                name: tool.name
            )
            return .toolSpec(spec)
        }
        return BedrockRuntime.ToolConfiguration(tools: bedrockTools)
    }

    private func parseResponse(_ response: BedrockRuntime.ConverseResponse) throws -> AgentTurnResult {
        guard let message = response.output.message else {
            throw UIXCuteError.bedrockError(underlying: BedrockClientError.unexpectedOutputFormat)
        }

        var content: [MessageContent] = []
        var toolCalls: [ToolCall] = []

        for block in message.content {
            switch block {
            case .text(let t):
                content.append(.text(t))
            case .toolUse(let tu):
                let inputDict = awsDocumentToDictionary(tu.input) ?? [:]
                let call = ToolCall(id: tu.toolUseId, name: tu.name, input: inputDict)
                toolCalls.append(call)
                content.append(.toolUse(id: tu.toolUseId, name: tu.name, input: inputDict))
            default:
                break
            }
        }

        let stopReason: AgentStopReason
        switch response.stopReason {
        case .endTurn:     stopReason = .endTurn
        case .toolUse:     stopReason = .toolUse
        case .maxTokens:   stopReason = .maxTokens
        default:           stopReason = .other
        }

        return AgentTurnResult(
            content: content,
            toolCalls: toolCalls,
            stopReason: stopReason
        )
    }

    // MARK: - AWSDocument conversion

    private func anyToAWSDocument(_ value: Any) -> AWSDocument? {
        switch value {
        case let s as String:
            return .string(s)
        case let b as Bool:
            return .boolean(b)
        case let i as Int:
            return .integer(i)
        case let d as Double:
            return .double(d)
        case let arr as [Any]:
            let docs = arr.compactMap { anyToAWSDocument($0) }
            return .array(docs)
        case let dict as [String: Any]:
            var result: [String: AWSDocument] = [:]
            for (k, v) in dict {
                if let doc = anyToAWSDocument(v) {
                    result[k] = doc
                }
            }
            return .map(result)
        default:
            return nil
        }
    }

    private func awsDocumentToDictionary(_ doc: AWSDocument) -> [String: Any]? {
        guard case .map(let map) = doc else { return nil }
        var result: [String: Any] = [:]
        for (k, v) in map {
            result[k] = awsDocumentToAny(v)
        }
        return result
    }

    private func awsDocumentToAny(_ doc: AWSDocument) -> Any {
        switch doc {
        case .string(let s):  return s
        case .integer(let i): return i
        case .double(let d):  return d
        case .boolean(let b): return b
        case .null:           return NSNull()
        case .array(let a):   return a.map { awsDocumentToAny($0) }
        case .map(let m):
            var result: [String: Any] = [:]
            for (k, v) in m { result[k] = awsDocumentToAny(v) }
            return result
        }
    }
}

// MARK: - UIXCute conversation types

public struct ConversationMessage: Sendable {
    public enum Role: Sendable { case user, assistant }
    public let role: Role
    public let content: [MessageContent]

    public init(role: Role, content: [MessageContent]) {
        self.role = role
        self.content = content
    }
}

/// Individual content block in a conversation turn.
public enum MessageContent {
    case text(String)
    /// Base64-encoded PNG image sent as a vision content block.
    case image(base64: String)
    case toolResult(id: String, content: [MessageContent], isError: Bool)
    case toolUse(id: String, name: String, input: [String: Any])
}

extension MessageContent: @unchecked Sendable {}

/// A tool call the model requested.
public struct ToolCall {
    public let id: String
    public let name: String
    public let input: [String: Any]
}

extension ToolCall: @unchecked Sendable {}

/// Parsed result of a single Bedrock Converse turn.
public struct AgentTurnResult: Sendable {
    /// Content blocks in the original order returned by Bedrock (text and tool_use blocks).
    public let content: [MessageContent]
    public let toolCalls: [ToolCall]
    public let stopReason: AgentStopReason
}

public enum AgentStopReason: Sendable {
    case endTurn, toolUse, maxTokens, other
}

enum BedrockClientError: Error {
    case unexpectedOutputFormat
}

// MARK: - Conversion extensions

private extension ConversationMessage {
    var toBedrockMessage: BedrockRuntime.Message {
        let role: BedrockRuntime.ConversationRole = self.role == .user ? .user : .assistant
        let blocks = content.map(\.toContentBlock)
        return BedrockRuntime.Message(content: blocks, role: role)
    }
}

private extension MessageContent {
    var toContentBlock: BedrockRuntime.ContentBlock {
        switch self {
        case .text(let t):
            return .text(t)
        case .image(let b64):
            let imageBlock = BedrockRuntime.ImageBlock(
                format: .png,
                source: .bytes(AWSBase64Data.base64(b64))
            )
            return .image(imageBlock)
        case .toolResult(let id, let contents, let isError):
            let resultContent: [BedrockRuntime.ToolResultContentBlock] = contents.compactMap { c in
                switch c {
                case .text(let t): return .text(t)
                case .image(let b64):
                    return .image(BedrockRuntime.ImageBlock(
                        format: .png,
                        source: .bytes(AWSBase64Data.base64(b64))
                    ))
                default: return nil
                }
            }
            let status: BedrockRuntime.ToolResultStatus = isError ? .error : .success
            let block = BedrockRuntime.ToolResultBlock(
                content: resultContent,
                status: status,
                toolUseId: id
            )
            return .toolResult(block)
        case .toolUse(let id, let name, let input):
            var docMap: [String: AWSDocument] = [:]
            for (k, v) in input {
                docMap[k] = anyToAWSDoc(v)
            }
            let block = BedrockRuntime.ToolUseBlock(
                input: .map(docMap),
                name: name,
                toolUseId: id
            )
            return .toolUse(block)
        }
    }
}

private func anyToAWSDoc(_ value: Any) -> AWSDocument {
    switch value {
    case let s as String:  return .string(s)
    case let b as Bool:    return .boolean(b)
    case let i as Int:     return .integer(i)
    case let d as Double:  return .double(d)
    case let arr as [Any]: return .array(arr.map { anyToAWSDoc($0) })
    case let dict as [String: Any]:
        return .map(dict.mapValues { anyToAWSDoc($0) })
    default: return .null
    }
}
