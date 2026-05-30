/// A single tool that the LLM can invoke.
public protocol UITool: Sendable {
    var definition: ToolDefinition { get }
    func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult
}
