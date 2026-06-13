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

    /// Returns a text-only description (accessibility tree). Use `contentBlocks()` to include screenshots.
    public func textDescription() -> String {
        guard let tree = accessibilityTree else {
            return "(no UI context available)"
        }
        return "\(accessibilityTreeMarker)\n\(tree)"
    }

    /// Returns the UI state as message content blocks, including an image block when a screenshot is present.
    public func contentBlocks() -> [MessageContent] {
        var blocks: [MessageContent] = []
        if let tree = accessibilityTree {
            blocks.append(.text("\(accessibilityTreeMarker)\n\(tree)"))
        }
        if let b64 = screenshotBase64 {
            blocks.append(.image(base64: b64))
        }
        return blocks.isEmpty ? [.text("(no UI context available)")] : blocks
    }
}
