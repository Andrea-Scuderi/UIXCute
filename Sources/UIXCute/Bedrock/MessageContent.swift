import SotoBedrockRuntime
import SotoCore

/// Individual content block in a conversation turn.
public enum MessageContent {
    case text(String)
    /// Base64-encoded PNG image sent as a vision content block.
    case image(base64: String)
    case toolResult(id: String, content: [MessageContent], isError: Bool)
    case toolUse(id: String, name: String, input: [String: Any])
}

extension MessageContent: @unchecked Sendable {}

extension MessageContent {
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
