import Testing
@testable import UIXCute

@Test func uiContextTextDescriptionIncludesTree() {
    let ctx = UIContext(accessibilityTree: "<button id=\"login\"/>")
    let desc = ctx.textDescription()
    #expect(desc.contains("<button id=\"login\"/>"))
}

@Test func uiContextTextDescriptionEmptyWhenNoData() {
    let ctx = UIContext()
    #expect(ctx.textDescription() == "(no UI context available)")
}

@Test func screenshotFallback_treePresent_contentBlocksHasTextOnly() {
    let ctx = UIContext(accessibilityTree: "<app><button id=\"login\"/></app>", screenshotBase64: nil)
    let blocks = ctx.contentBlocks()
    #expect(blocks.count == 1)
    guard case .text(let t) = blocks[0] else {
        Issue.record("Expected a single text block")
        return
    }
    #expect(t.contains("login"))
}

// MARK: - truncatingTree

@Test func truncatingTree_withinLimit_returnsUnchanged() {
    let tree = (1...5).map { "Line \($0)" }.joined(separator: "\n")
    let ctx = UIContext(accessibilityTree: tree)
    let result = ctx.truncatingTree(maxLines: 10)
    #expect(result.accessibilityTree == tree)
}

@Test func truncatingTree_exceedsLimit_truncatesAndAppendMarker() throws {
    let tree = (1...10).map { "Line \($0)" }.joined(separator: "\n")
    let ctx = UIContext(accessibilityTree: tree)
    let result = ctx.truncatingTree(maxLines: 5)
    let truncated = try #require(result.accessibilityTree)
    let lines = truncated.components(separatedBy: "\n")
    #expect(lines.count == 6)          // 5 kept + 1 marker
    #expect(lines.first == "Line 1")
    #expect(lines.last?.contains("5 more lines") == true)
}

@Test func truncatingTree_nilLimit_returnsUnchanged() {
    let tree = (1...100).map { "Line \($0)" }.joined(separator: "\n")
    let ctx = UIContext(accessibilityTree: tree)
    let result = ctx.truncatingTree(maxLines: nil)
    #expect(result.accessibilityTree == tree)
}

@Test func truncatingTree_preservesScreenshot() {
    let ctx = UIContext(
        accessibilityTree: (1...10).map { "L\($0)" }.joined(separator: "\n"),
        screenshotBase64: "abc=="
    )
    let result = ctx.truncatingTree(maxLines: 3)
    #expect(result.screenshotBase64 == "abc==")
}

@Test func screenshotFallback_treeEmpty_contentBlocksHasImageOnly() {
    let ctx = UIContext(accessibilityTree: nil, screenshotBase64: "iVBORw0KGgo=")
    let blocks = ctx.contentBlocks()
    #expect(blocks.count == 1)
    guard case .image(let b64) = blocks[0] else {
        Issue.record("Expected a single image block")
        return
    }
    #expect(b64 == "iVBORw0KGgo=")
}

@Test func screenshotOnly_nilTree_contentBlocksHasImageOnly() {
    // Regression: when accessibilityTree is nil (screenshotOnly mode) and a SpringBoard alert
    // was active, captureContext used to build UIContext with a non-nil accessibilityTree
    // containing only the alert section, causing contentBlocks() to emit an extra .text block.
    // captureContext now guards on tree != nil before calling appendingSystemAlertSection.
    let ctx = UIContext(accessibilityTree: nil, screenshotBase64: "iVBORw0KGgo=")
    let blocks = ctx.contentBlocks()
    #expect(blocks.count == 1)
    if case .image = blocks[0] { } else {
        Issue.record("Expected a single .image block, got \(blocks[0])")
    }
}
