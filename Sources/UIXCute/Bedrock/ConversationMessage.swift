import SotoBedrockRuntime

public struct ConversationMessage: Sendable {
    public enum Role: Sendable { case user, assistant }
    public let role: Role
    public let content: [MessageContent]

    public init(role: Role, content: [MessageContent]) {
        self.role = role
        self.content = content
    }
}

extension ConversationMessage {
    var toBedrockMessage: BedrockRuntime.Message {
        let role: BedrockRuntime.ConversationRole = self.role == .user ? .user : .assistant
        let blocks = content.map(\.toContentBlock)
        return BedrockRuntime.Message(content: blocks, role: role)
    }
}
