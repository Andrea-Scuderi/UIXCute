/// Controls how the agent perceives the current UI state.
public enum PerceptionMode: Sendable {
    /// Only the XCUIApplication accessibility hierarchy (lower token cost).
    case accessibilityTree
    /// Only a base64-encoded PNG screenshot.
    case screenshotOnly
    /// Both accessibility tree and screenshot (highest fidelity, highest cost).
    case screenshotAndAccessibilityTree
    /// Accessibility tree when available; screenshot only when the tree is empty.
    /// Balances cost and fidelity for apps with custom or canvas-rendered views.
    case screenshotFallback
}
