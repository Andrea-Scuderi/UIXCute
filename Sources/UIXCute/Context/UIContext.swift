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

    /// Returns a copy of this context with the accessibility tree truncated to `maxLines` lines.
    /// Lines beyond the limit are replaced with a trailing "… N more lines" marker so the model
    /// knows content was cut. No-ops when `maxLines` is `nil` or the tree is within the limit.
    public func truncatingTree(maxLines: Int?) -> UIContext {
        guard let limit = maxLines, let tree = accessibilityTree else { return self }
        let lines = tree.components(separatedBy: "\n")
        guard lines.count > limit else { return self }
        let dropped = lines.count - limit
        let truncated = lines.prefix(limit).joined(separator: "\n")
            + "\n… \(dropped) more line\(dropped == 1 ? "" : "s") truncated — scroll to reveal more"
        return UIContext(accessibilityTree: truncated, screenshotBase64: screenshotBase64)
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
