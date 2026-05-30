/// Abstract description of a tool exposed to the Bedrock model.
/// Marked @unchecked Sendable because inputSchema is a compile-time literal dict that is never mutated.
public struct ToolDefinition: @unchecked Sendable {
    public let name: String
    public let description: String
    /// JSON Schema object describing the tool's input parameters.
    public let inputSchema: [String: Any]

    public init(name: String, description: String, inputSchema: [String: Any]) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }
}
