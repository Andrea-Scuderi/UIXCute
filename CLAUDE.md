# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
swift build                        # build the package
swift test                         # run all tests
swift test --filter <TestName>     # run a single test by name
swift package resolve              # re-resolve dependencies
```

## Architecture

UIXCute is a Swift Package SDK that enables **agentic UI testing** in Xcode. A natural-language prompt describes a test goal; the SDK drives XCUIAutomation through an AI agent loop backed by AWS Bedrock.

### Execution flow

```
UIXCuteAgent (public, XCTest-only)
  └── AgentLoop (actor, XCTest-free)
        ├── captures UIContext via ActionExecutorProtocol
        │     └── UIContext { accessibilityTree?, screenshotBase64? }
        ├── builds [MessageContent] via userContent(header:context:)
        │     └── .text(goal + accessibility tree)  +  .image(base64:) if screenshot present
        ├── trims stale screenshots via droppingStaleScreenshots(from:)
        │     └── keeps only the most recent .image block; replaces older ones with placeholder text
        │         (.screenshotFallback: fallback decision made in XCUIActionExecutor, not here)
        ├── sends conversation + tool definitions to BedrockAgentClient
        ├── receives AgentTurnResult (text + []ToolCall)
        ├── dispatches each ToolCall to a UITool implementation
        │     └── UITool returns ToolExecutionResult.success([MessageContent])
        │           — may include .image(base64:) for getContext results
        └── loops until terminate tool is called or limits hit
```

### Key design boundary

`AgentLoop`, all `UITool` implementations, and `BedrockAgentClient` **do not import XCTest**. They interact with the app exclusively through `ActionExecutorProtocol`. Only `UIXCuteAgent`, `XCUIActionExecutor`, `AccessibilityCapture`, and `ScreenshotCapture` are wrapped in `#if canImport(XCTest)`.

This boundary means the agent logic is unit-testable without a device or simulator — use `MockActionExecutor` from the test target.

### MessageContent and screenshot pipeline

`MessageContent` is the internal content-block type used throughout the SDK:

```swift
public enum MessageContent {
    case text(String)
    case image(base64: String)                              // PNG, base64-encoded
    case toolResult(id: String, content: [MessageContent], isError: Bool)
    case toolUse(id: String, name: String, input: [String: Any])
}
```

`UIContext.contentBlocks()` returns the right mix for a given perception mode:
- `.accessibilityTree` → `[.text("## Accessibility Tree\n...")]`
- `.screenshotOnly` → `[.image(base64: ...)]`
- `.screenshotAndAccessibilityTree` → `[.text("## Accessibility Tree\n..."), .image(base64: ...)]`
- `.screenshotFallback` → `[.text("## Accessibility Tree\n...")]` when tree is non-empty, or `[.image(base64: ...)]` when tree is empty — decided in `XCUIActionExecutor.captureContext`, not in `contentBlocks()`

`ToolExecutionResult.success` carries `[MessageContent]` (not a plain `String`), so `getContext` can return an image block alongside text. All other tools wrap their text in `[.text("...")]`.

**Screenshot trimming** — `droppingStaleScreenshots(from:)` is a module-level free function (testable without the actor) called by `AgentLoop` before every `converse` request. It walks `history` front-to-back and replaces every `.image` block except the last one with `.text("[screenshot replaced by latest]")`. This keeps screenshot token cost O(n) instead of O(n²) across steps.

### Bedrock / soto v7 type reference

The Converse API uses these soto types (easy to get wrong):

| Purpose | Type |
|---|---|
| Request | `BedrockRuntime.ConverseRequest` |
| Response | `BedrockRuntime.ConverseResponse` → `.output.message: Message?` |
| Stop reason | `BedrockRuntime.StopReason` (`.endTurn`, `.toolUse`, `.maxTokens`) |
| Document | `AWSDocument` from `SotoCore` (NOT `BedrockRuntime.Document`) |
| Tool schema | `BedrockRuntime.ToolInputSchema(json: AWSDocument?)` |
| System block | `BedrockRuntime.SystemContentBlock.text(String)` — enum case, not struct |
| AWSClient | `AWSClient(credentialProvider: .default)` — no `httpClientProvider` in v7 |
| Image block | `BedrockRuntime.ImageBlock(format: .png, source: .bytes(AWSBase64Data.base64(b64)))` |
| Tool result image | `BedrockRuntime.ToolResultContentBlock.image(ImageBlock(...))` — Claude 3+ / Nova only |

### Adding a new tool

1. Create `Sources/UIXCute/Tools/MyTool.swift` conforming to `UITool`.
2. Implement `definition: ToolDefinition` (name, description, JSON Schema dict) and `execute(input:executor:)`.
   - Return `ToolExecutionResult.success([MessageContent])` — wrap plain strings in `[.text("...")]`.
   - Return `ToolExecutionResult.success([.text(...), .image(base64: ...)])` if the result includes a screenshot.
3. Register it in `AgentLoop.init` alongside the existing tools.
4. Add the corresponding action to `ActionExecutorProtocol` and `XCUIActionExecutor`.

### AWS credentials and model selection

The SDK uses soto's default credential chain at runtime: `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_REGION` environment variables, then `~/.aws/credentials`, then IAM instance metadata. Set the env vars in the Xcode scheme for local development.

Two additional environment variables are read by `BedrockAgentClient.init`:

| Variable | Default | Purpose |
|---|---|---|
| `BEDROCK_MODEL_ID` | `us.anthropic.claude-haiku-4-5-20251001-v1:0` | Bedrock model ID for inference |
| `BEDROCK_API_KEY` | *(unset)* | Sets `Authorization: Bearer <key>` via `.empty` credential provider + header middleware; also enables `retryPolicy: .exponential()` |

Model resolution order: `UIXCuteConfiguration.modelId` (passed through `UIXCuteAgent`) → `BEDROCK_MODEL_ID` env var → `us.anthropic.claude-haiku-4-5-20251001-v1:0`. `BedrockAgentClient.init` also accepts `modelId: String?` directly when used outside `UIXCuteAgent`.

### Swift 6 / concurrency notes

- The package runs in strict Swift 6 mode (`swiftLanguageModes: [.v6]`).
- `ToolDefinition` and `ToolCall` are `@unchecked Sendable` because their `[String: Any]` fields are compile-time constants / short-lived call arguments — never mutated after init.
- All XCUIElement interactions in `XCUIActionExecutor` are dispatched via `MainActor`.
