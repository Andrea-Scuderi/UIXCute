import Foundation

/// A snapshot of the current application UI state sent to the LLM each turn.
public struct UIContext: Sendable {
    /// Formatted XCUIApplication accessibility hierarchy (nil if perception mode excludes it).
    public let accessibilityTree: String?
    /// Base64-encoded PNG screenshot (nil if perception mode excludes it).
    public let screenshotBase64: String?

    public init(accessibilityTree: String? = nil, screenshotBase64: String? = nil) {
        self.accessibilityTree = accessibilityTree
        self.screenshotBase64 = screenshotBase64
    }

    /// Returns a text description suitable for inclusion in a Bedrock message.
    public func textDescription() -> String {
        var parts: [String] = []
        if let tree = accessibilityTree {
            parts.append("## Accessibility Tree\n\(tree)")
        }
        if screenshotBase64 != nil {
            parts.append("## Screenshot\n(see image content block)")
        }
        return parts.isEmpty ? "(no UI context available)" : parts.joined(separator: "\n\n")
    }
}
