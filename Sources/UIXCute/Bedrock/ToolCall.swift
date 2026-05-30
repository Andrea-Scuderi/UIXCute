/// A tool call the model requested.
public struct ToolCall {
    public let id: String
    public let name: String
    public let input: [String: Any]
}

extension ToolCall: @unchecked Sendable {}
