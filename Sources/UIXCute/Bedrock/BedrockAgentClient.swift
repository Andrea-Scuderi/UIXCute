import Foundation
import SotoBedrockRuntime
import SotoCore

/// Wraps SotoBedrockRuntime's Converse API.
/// Note: `BedrockRuntime.ConverseResponse` is the soto response type;
/// `AgentTurnResult` is UIXCute's internal response wrapper.
public final class BedrockAgentClient: LLMClientProtocol {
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

        let tokenUsage = TokenUsage(
            inputTokens: response.usage.inputTokens,
            outputTokens: response.usage.outputTokens
        )

        return AgentTurnResult(
            content: content,
            toolCalls: toolCalls,
            stopReason: stopReason,
            tokenUsage: tokenUsage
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
