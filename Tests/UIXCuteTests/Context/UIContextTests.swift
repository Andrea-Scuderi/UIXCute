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
