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
        ├── sends conversation + tool definitions to BedrockAgentClient
        ├── receives AgentTurnResult (text + []ToolCall)
        ├── dispatches each ToolCall to a UITool implementation
        │     └── UITool calls back into ActionExecutorProtocol
        └── loops until terminate tool is called or limits hit
```

### Key design boundary

`AgentLoop`, all `UITool` implementations, and `BedrockAgentClient` **do not import XCTest**. They interact with the app exclusively through `ActionExecutorProtocol`. Only `UIXCuteAgent`, `XCUIActionExecutor`, `AccessibilityCapture`, and `ScreenshotCapture` are wrapped in `#if canImport(XCTest)`.

This boundary means the agent logic is unit-testable without a device or simulator — use `MockActionExecutor` from the test target.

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

### Adding a new tool

1. Create `Sources/UIXCute/Tools/MyTool.swift` conforming to `UITool`.
2. Implement `definition: ToolDefinition` (name, description, JSON Schema dict) and `execute(input:executor:)`.
3. Register it in `AgentLoop.init` alongside the existing tools.
4. Add the corresponding action to `ActionExecutorProtocol` and `XCUIActionExecutor`.

### AWS credentials

The SDK uses soto's default credential chain at runtime: `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_REGION` environment variables, then `~/.aws/credentials`, then IAM instance metadata. Set the env vars in the Xcode scheme for local development.

### Swift 6 / concurrency notes

- The package runs in strict Swift 6 mode (`swiftLanguageModes: [.v6]`).
- `ToolDefinition` and `ToolCall` are `@unchecked Sendable` because their `[String: Any]` fields are compile-time constants / short-lived call arguments — never mutated after init.
- All XCUIElement interactions in `XCUIActionExecutor` are dispatched via `MainActor`.
