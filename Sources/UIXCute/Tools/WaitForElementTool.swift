import Foundation

public struct WaitForElementTool: UITool {
    public let definition = ToolDefinition(
        name: "waitForElement",
        description: "Wait until an element appears in the UI. Returns 'found' or 'not found'.",
        inputSchema: [
            "type": "object",
            "properties": [
                "identifier": [
                    "type": "string",
                    "description": "Accessibility identifier of the element to wait for."
                ],
                "label": [
                    "type": "string",
                    "description": "Accessibility label of the element to wait for."
                ],
                "timeout": [
                    "type": "number",
                    "description": "Maximum seconds to wait. Defaults to the agent's configured stepTimeout."
                ]
            ]
        ]
    )

    private let defaultTimeout: TimeInterval

    public init(defaultTimeout: TimeInterval = 15) {
        self.defaultTimeout = defaultTimeout
    }

    public func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult {
        let identifier = input["identifier"] as? String
        let label = input["label"] as? String
        // Accept numeric string — small models occasionally emit timeout as a string.
        let timeout: TimeInterval
        if let t = input["timeout"] as? TimeInterval {
            timeout = t
        } else if let s = input["timeout"] as? String, let d = Double(s) {
            timeout = d
        } else {
            timeout = defaultTimeout
        }

        guard identifier != nil || label != nil else {
            throw UIXCuteError.malformedToolInput(tool: "waitForElement", detail: "provide at least one of identifier or label")
        }

        let found = try await executor.waitForElement(identifier: identifier, label: label, timeout: timeout)
        return .success([.text(found ? "Element found." : "Element not found within \(timeout) seconds.")])
    }
}
