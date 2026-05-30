import Testing
@testable import UIXCute

// MARK: - droppingStaleScreenshots tests

@Test func droppingStaleScreenshots_noImages_returnsHistoryUnchanged() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal: tap login")])
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text(let t) = result[0].content[0] else {
        Issue.record("Expected text block")
        return
    }
    #expect(t == "Goal: tap login")
}

@Test func droppingStaleScreenshots_singleImage_returnsHistoryUnchanged() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal"), .image(base64: "abc")])
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .image(let b64) = result[0].content[1] else {
        Issue.record("Expected image block to be kept")
        return
    }
    #expect(b64 == "abc")
}

@Test func droppingStaleScreenshots_twoImagesInSameMessage_replacesFirst() {
    let history = [
        ConversationMessage(role: .user, content: [
            .image(base64: "img1"),
            .image(base64: "img2"),
        ])
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text(let placeholder) = result[0].content[0] else {
        Issue.record("Expected first image replaced with text placeholder")
        return
    }
    #expect(placeholder == "[screenshot replaced by latest]")
    guard case .image(let b64) = result[0].content[1] else {
        Issue.record("Expected second image to be kept")
        return
    }
    #expect(b64 == "img2")
}

@Test func droppingStaleScreenshots_imagesAcrossMessages_keepsOnlyLast() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal"), .image(base64: "img1")]),
        ConversationMessage(role: .assistant, content: [.toolUse(id: "t1", name: "getContext", input: [:])]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t1", content: [.text("Accessibility Tree"), .image(base64: "img2")], isError: false)
        ]),
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text(let placeholder) = result[0].content[1] else {
        Issue.record("Expected img1 to be replaced")
        return
    }
    #expect(placeholder == "[screenshot replaced by latest]")
    guard case .toolResult(_, let nested, _) = result[2].content[0],
          case .image(let b64) = nested[1] else {
        Issue.record("Expected img2 kept inside tool result")
        return
    }
    #expect(b64 == "img2")
}

@Test func droppingStaleScreenshots_threeImages_keepsOnlyLast() {
    let history = [
        ConversationMessage(role: .user, content: [.image(base64: "img1")]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t1", content: [.image(base64: "img2")], isError: false)
        ]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t2", content: [.image(base64: "img3")], isError: false)
        ]),
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text = result[0].content[0],
          case .toolResult(_, let n1, _) = result[1].content[0], case .text = n1[0],
          case .toolResult(_, let n2, _) = result[2].content[0], case .image(let b64) = n2[0] else {
        Issue.record("Expected first two images replaced, third kept")
        return
    }
    #expect(b64 == "img3")
}

@Test func droppingStaleScreenshots_preservesNonImageContent() {
    let history = [
        ConversationMessage(role: .user, content: [.text("Goal"), .image(base64: "img1")]),
        ConversationMessage(role: .assistant, content: [
            .text("thinking"),
            .toolUse(id: "t1", name: "tap", input: ["label": "Login"]),
        ]),
        ConversationMessage(role: .user, content: [
            .toolResult(id: "t1", content: [.text("Tapped")], isError: false),
            .image(base64: "img2"),
        ]),
    ]
    let result = droppingStaleScreenshots(from: history)
    guard case .text(let goal) = result[0].content[0] else { Issue.record("goal text lost"); return }
    #expect(goal == "Goal")
    guard case .text(let thinking) = result[1].content[0] else { Issue.record("thinking text lost"); return }
    #expect(thinking == "thinking")
    guard case .toolUse(let id, let name, _) = result[1].content[1] else { Issue.record("toolUse lost"); return }
    #expect(id == "t1")
    #expect(name == "tap")
    guard case .text = result[0].content[1] else { Issue.record("img1 not replaced"); return }
    guard case .image(let b64) = result[2].content[1] else { Issue.record("img2 not kept"); return }
    #expect(b64 == "img2")
}

// MARK: - AgentLoop integration test

@Test func agentLoop_terminatesSuccessfullyWithMockClient() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [.terminate(success: true, reason: "Login verified")]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)
    try await loop.run(goal: "Tap login and verify success")
    #expect(client.callCount == 1)
}
