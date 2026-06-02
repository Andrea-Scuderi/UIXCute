/// Individual content block in a conversation turn.
public enum MessageContent {
    case text(String)
    /// Base64-encoded PNG image sent as a vision content block.
    case image(base64: String)
    case toolResult(id: String, content: [MessageContent], isError: Bool)
    case toolUse(id: String, name: String, input: [String: Any])
}

extension MessageContent: @unchecked Sendable {}
