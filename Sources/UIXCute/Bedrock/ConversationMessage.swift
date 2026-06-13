public struct ConversationMessage: Sendable {
    public enum Role: Sendable { case user, assistant }
    public let role: Role
    public let content: [MessageContent]

    public init(role: Role, content: [MessageContent]) {
        self.role = role
        self.content = content
    }
}
