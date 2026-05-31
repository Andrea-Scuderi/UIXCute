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

### Folder structure

```
Sources/UIXCute/
├── Agent/
│   ├── AgentExecutionReport.swift   # ToolExecutionStep + AgentExecutionReport — QE audit trail
│   ├── AgentLoop.swift              # actor — agentic loop, XCTest-free
│   └── UIXCuteAgent.swift           # public entry point, XCTest-only
├── Bedrock/
│   ├── AgentStopReason.swift        # enum mapping Bedrock stop reasons
│   ├── AgentTurnResult.swift        # struct returned by BedrockClientProtocol.converse
│   ├── BedrockAgentClient.swift     # concrete soto v7 implementation
│   ├── BedrockClientError.swift     # Bedrock-specific error cases
│   ├── BedrockClientProtocol.swift  # ISP boundary — injectable/mockable
│   ├── ConversationMessage.swift    # role + [MessageContent], maps to Bedrock Message
│   ├── MessageContent.swift         # content-block enum, maps to Bedrock ContentBlock
│   └── ToolCall.swift               # tool invocation from model response
├── Context/
│   ├── AccessibilityCapture.swift   # XCTest-only — reads XCUI accessibility tree
│   ├── ScreenshotCapture.swift      # XCTest-only — captures PNG screenshot
│   └── UIContext.swift              # value type: accessibilityTree? + screenshotBase64?
├── Tools/
│   ├── ActionExecutorProtocol.swift # DIP boundary — all UI actions go through here
│   ├── GetContextTool.swift         # tool: capture UI state and return to model
│   ├── ScrollDirection.swift        # enum: up/down/left/right
│   ├── ScrollTool.swift             # tool: scroll a container
│   ├── SwipeDirection.swift         # enum: up/down/left/right
│   ├── SwipeTool.swift              # tool: swipe gesture
│   ├── TapTool.swift                # tool: tap an element
│   ├── TerminateTool.swift          # tool: end the agent loop (success or failure)
│   ├── ToolDefinition.swift         # name + description + JSON Schema for Bedrock
│   ├── ToolExecutionResult.swift    # .success([MessageContent]) | .terminate(…)
│   ├── TypeTextTool.swift           # tool: type text into a field
│   ├── UITool.swift                 # protocol every tool conforms to (ISP)
│   └── WaitForElementTool.swift     # tool: poll until element appears
├── XCUIAutomation/
│   ├── XCUIAccessibilityParser.swift  # XCTest-only — walks XCUI tree to text
│   └── XCUIActionExecutor.swift       # XCTest-only — implements ActionExecutorProtocol
├── PerceptionMode.swift             # enum: accessibilityTree / screenshotOnly / …
├── UIXCute.swift                    # re-exports, public API surface
├── UIXCuteConfiguration.swift       # value type: modelId, timeouts, perceptionMode
└── UIXCuteError.swift               # public error enum

Tests/UIXCuteTests/
├── Agent/
│   ├── AgentExecutionReportTests.swift
│   └── AgentLoopTests.swift
├── Bedrock/
│   └── BedrockAgentClientTests.swift
├── Context/
│   └── UIContextTests.swift
├── Mocks/
│   ├── MockActionExecutor.swift     # test double for ActionExecutorProtocol
│   └── MockBedrockClient.swift      # test double for BedrockClientProtocol
├── Tools/
│   ├── SwipeToolTests.swift
│   ├── TapToolTests.swift
│   ├── TerminateToolTests.swift
│   ├── TypeTextToolTests.swift
│   └── WaitForElementToolTests.swift
├── MockExecutorTests.swift
└── UIXCuteConfigurationTests.swift
```

The test folder mirrors the source folder so each production file has an obvious test counterpart. Mock objects live in `Tests/UIXCuteTests/Mocks/` and are shared across test groups.

### SOLID principles applied

| Principle | Where |
|---|---|
| **S**ingle Responsibility | One type per file; each `UITool` handles exactly one gesture or action |
| **O**pen/Closed | New tools are added by creating a new `UITool` conformance — `AgentLoop` and `ActionExecutorProtocol` are not modified |
| **L**iskov Substitution | `MockActionExecutor` and `MockBedrockClient` are drop-in replacements in tests; `BedrockAgentClient` is swapped for `MockBedrockClient` without changing `AgentLoop` |
| **I**nterface Segregation | `UITool` (tool execution), `ActionExecutorProtocol` (UI actions), and `BedrockClientProtocol` (LLM comms) are three narrow protocols — no fat interfaces |
| **D**ependency Inversion | `AgentLoop` depends on `BedrockClientProtocol` and `ActionExecutorProtocol`, never on concrete types; concrete types flow in via `init` |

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

### Execution report

`run(goal:)`, `step(_:)`, and `assert(_:)` are all `@discardableResult` and return `AgentExecutionReport`. The report is built by `AgentLoop` regardless of success or failure and stored in `AgentLoop.lastExecutionReport` (a `private(set)` actor property exposed via `UIXCuteAgent.lastExecutionReport`).

```swift
public struct ToolExecutionStep: @unchecked Sendable {
    public let stepIndex: Int          // 0-based call order within a single run/step/assert
    public let toolName: String        // e.g. "tap", "typeText", "(implicit success)"
    public let input: [String: Any]    // raw input dict passed by the model
    public let resultSummary: String   // text extracted from ToolExecutionResult
}

public struct AgentExecutionReport: Sendable {
    public enum Outcome: Sendable {
        case success(reason: String)
        case failure(reason: String)
    }
    public let goal: String
    public let steps: [ToolExecutionStep]
    public let outcome: Outcome
    public let duration: TimeInterval
}
```

**How steps are collected** — `AgentLoop.loop()` appends a `ToolExecutionStep` immediately after every `executeToolCall` resolves (both `.success` and `.terminate` branches). The implicit-success path (endTurn without tool calls) appends a synthetic step with `toolName: "(implicit success)"`. Step counters reset at the start of each `run/step/assert` call.

**Failure path** — `run/step/assert` each wrap `loop()` in `do/catch`. On throw, the partial `executionSteps` are used to build a `.failure` report, stored in `lastExecutionReport`, and the original error is re-thrown. This lets callers inspect the trace after catching:

```swift
do {
    let report = try await agent.run(goal: "...")
} catch {
    let report = await agent.lastExecutionReport  // partial trace
    throw error
}
```

**`resultSummary` extraction** — for `.success([MessageContent])`, text blocks are `compactMap`ped and joined with `"\n"`. Image blocks are omitted from the summary (the full content is still sent to the model via `toolResultContents`).

### Key design boundary

`AgentLoop`, all `UITool` implementations, and `BedrockAgentClient` **do not import XCTest**. They interact with the app exclusively through `ActionExecutorProtocol`. Only `UIXCuteAgent`, `XCUIActionExecutor`, `AccessibilityCapture`, and `ScreenshotCapture` are wrapped in `#if canImport(XCTest)`.

This boundary means the agent logic is unit-testable without a device or simulator — use `MockActionExecutor` and `MockBedrockClient` from `Tests/UIXCuteTests/Mocks/`.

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
5. Add a test file at `Tests/UIXCuteTests/Tools/MyToolTests.swift`.

### AWS credentials and model selection

**AWS credentials** — the SDK delegates to soto's default credential chain: `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` environment variables, then `~/.aws/credentials`, then IAM instance metadata. Set the env vars in the Xcode scheme for local development.

`BedrockAgentClient.init` reads these additional environment variables directly (not via the credential chain):

| Variable | Default | Purpose |
|---|---|---|
| `AWS_REGION` | `us-east-1` | AWS region for the Bedrock endpoint |
| `BEDROCK_MODEL_ID` | `us.anthropic.claude-haiku-4-5-20251001-v1:0` | Bedrock model ID for inference |
| `BEDROCK_API_KEY` | *(unset)* | Sets `Authorization: Bearer <key>` via `.empty` credential provider + header middleware; also enables `retryPolicy: .exponential()` |

**Region resolution order:** `UIXCuteConfiguration.region` → `AWS_REGION` env var → `"us-east-1"`.

**Model resolution order:** `UIXCuteConfiguration.modelId` (passed through `UIXCuteAgent`) → `BEDROCK_MODEL_ID` env var → `"us.anthropic.claude-haiku-4-5-20251001-v1:0"`. `BedrockAgentClient.init` also accepts `modelId: String?` and `region: String?` directly when used outside `UIXCuteAgent`.

### Swift 6 / concurrency notes

- The package runs in strict Swift 6 mode (`swiftLanguageModes: [.v6]`).
- `ToolDefinition` and `ToolCall` are `@unchecked Sendable` because their `[String: Any]` fields are compile-time constants / short-lived call arguments — never mutated after init.
- All XCUIElement interactions in `XCUIActionExecutor` are dispatched via `MainActor`.
