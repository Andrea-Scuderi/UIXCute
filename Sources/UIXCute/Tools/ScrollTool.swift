import Foundation

/// Single scrolling/swiping gesture tool. Omitting `identifier` swipes the whole screen
/// (the most reliable way to reveal off-screen content); passing one scrolls that specific
/// container. Merging the former `swipe` and `scroll` tools into one reduces wrong-tool
/// selection on small models, which struggled to distinguish two near-identical gestures.
public struct ScrollTool: UITool {
    public let definition = ToolDefinition(
        name: "scroll",
        description: "Scroll in a direction to reveal more content. Omit `identifier` to scroll the whole screen, or pass the identifier of a specific scrollable container (table, collection, scroll view).",
        inputSchema: [
            "type": "object",
            "properties": [
                "direction": [
                    "type": "string",
                    "enum": ["up", "down", "left", "right"],
                    "description": "Scroll direction."
                ],
                "identifier": [
                    "type": "string",
                    "description": "Accessibility identifier of the scrollable container. Omit to scroll the whole screen."
                ]
            ],
            "required": ["direction"]
        ]
    )

    public init() {}

    public func execute(input: [String: Any], executor: any ActionExecutorProtocol) async throws -> ToolExecutionResult {
        // Normalise to lowercase so "Down", "DOWN", etc. all work.
        guard let rawDir = input["direction"] as? String,
              let direction = ScrollDirection(rawValue: rawDir.lowercased()) else {
            throw UIXCuteError.malformedToolInput(tool: "scroll", detail: "'direction' must be one of: up, down, left, right")
        }
        let dirStr = rawDir.lowercased()

        if let identifier = input["identifier"] as? String {
            try await executor.scroll(direction: direction, identifier: identifier)
            return .success([.text("Scrolled \(dirStr) in \(identifier)")])
        }
        // No container given — swipe the whole screen, which works even without a scroll view.
        try await executor.swipe(direction: SwipeDirection(rawValue: dirStr) ?? .up, identifier: nil)
        return .success([.text("Scrolled \(dirStr) on screen")])
    }
}
