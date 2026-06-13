# Agent Loop

This document describes how UIXCute's agentic loop works internally — from a `run(goal:)` call to the final `AgentExecutionReport`.

← [Back to README](../README.md)

---

## Overview

```mermaid
flowchart TD
    A([run / step / assert]) --> B[Capture UIContext\naccessibility tree and/or screenshot]
    B --> C[Trim stale context\ndroppingStaleScreenshots\ndroppingStaleAccessibilityTrees]
    C --> D[Build user message\ngoal header + context blocks]
    D --> E[Send to LLM\nvia LLMClientProtocol\nsystem prompt + history + tool definitions]
    E --> F{AgentTurnResult}

    F -- tool calls --> G[For each ToolCall\ndispatch to UITool]
    G --> H[Execute via\nActionExecutorProtocol]
    H --> I{Result}

    I -- terminate --> J[Build AgentExecutionReport\nsuccess or failure]
    J --> K([Return report])

    I -- success --> L[Append fresh UIContext\nto tool result\nauto-context]
    L --> M[Append ToolExecutionStep\nto report trace]
    M --> C

    F -- end turn\nno tool calls --> N[Implicit success\nappend synthetic step]
    N --> J

    E -- throws --> O[Build partial\nAgentExecutionReport\nfailure]
    O --> P([Re-throw error])

    subgraph tap ["tap — SpringBoard fallback"]
        H --> SA{System alert\nactive?}
        SA -- yes, element not in app tree --> SB[Find button in\nSpringBoard alert]
        SB --> SC[Tap via SpringBoard]
        SA -- no --> SD[Tap via app\nXCUIElement]
    end
```

---

## Step-by-step description

### 1. Capture UIContext

`XCUIActionExecutor.captureContext` calls `waitForUISettle()` before snapshotting — it polls the accessibility tree every 0.1 s and returns once two consecutive snapshots match, catching in-flight animations that XCUITest's idle sync alone misses. The result is a `UIContext` value:

```
UIContext {
    accessibilityTree: String?    // XCUI element hierarchy as text
    screenshotBase64: String?     // PNG, base64-encoded, downscaled to ≤1024 px by default
}
```

Which fields are populated depends on `UIXCuteConfiguration.perceptionMode`:

| Mode | Tree | Screenshot |
|---|---|---|
| `.accessibilityTree` *(default)* | ✓ | — |
| `.screenshotOnly` | — | ✓ |
| `.screenshotAndAccessibilityTree` | ✓ | ✓ |
| `.screenshotFallback` | ✓ (when non-empty) | ✓ (when tree is empty) |

### 2. Trim stale context

Before every `converse` call, `historyDroppingStaleContext()` composes two free functions over the conversation history:

- **`droppingStaleScreenshots`** — replaces every `.image` block except the most recent one with `.text("[screenshot replaced by latest]")`.
- **`droppingStaleAccessibilityTrees`** — replaces every `## Accessibility Tree` section except the most recent with a placeholder, preserving any preceding text.

Both scan top-level blocks and blocks nested inside `.toolResult`. This keeps token cost **O(n)** in the number of steps rather than O(n²).

### 3. Build the user message

`userContent(header:context:)` assembles `[MessageContent]` from the goal text and the `UIContext` content blocks. On the first turn the full goal is included; on subsequent turns the context blocks are appended to the ongoing conversation.

### 4. Send to LLM

`LLMClientProtocol.converse(system:messages:tools:)` is the shared interface for all backends:

| Backend | Implementation | Transport |
|---|---|---|
| AWS Bedrock | `BedrockAgentClient` | Soto v7 `ConverseRequest` |
| Ollama | `OllamaAgentClient` | URLSession `POST /api/chat` |

The system prompt instructs the model about available tools, the SpringBoard alert convention, and the terminate protocol.

### 5. Dispatch tool calls

Each `ToolCall` from `AgentTurnResult` is dispatched to the matching `UITool` implementation:

| Tool | Action |
|---|---|
| `tap` | Tap element by identifier or label; falls back to SpringBoard alert |
| `typeText` | Type text into a field |
| `scroll` | Scroll or swipe the screen or a container |
| `waitForElement` | Poll until an element appears |
| `terminate` | End the loop with success or failure |

### 6. Auto-context

After every non-terminate tool call resolves, `AgentLoop` captures a fresh `UIContext` and appends its content blocks to that tool's `toolResult`. The model therefore sees the post-action UI state on the very next turn — without spending a separate turn calling `getContext` (which is no longer a registered tool).

### 7. SpringBoard alert handling

`tap` goes through a two-phase lookup:

1. Find the element in the app's XCUI accessibility tree by `identifier` then `label`.
2. If not found and a SpringBoard alert is active, find the button inside the alert and tap it there.

The model is told about active alerts via a `## System Alert (SpringBoard)` section appended to the accessibility tree during context capture. Stale-context trimming collapses old copies for free because the section lives inside the same `## Accessibility Tree` block.

### 8. AgentExecutionReport

A `ToolExecutionStep` is appended after every tool call resolves (both success and terminate). On error, the partial step list is used to build a `.failure` report before the error is re-thrown. The report is also stored in `AgentLoop.lastExecutionReport` so callers can inspect the trace even after catching:

```swift
do {
    let report = try await agent.run(goal: "...")
} catch {
    let partial = await agent.lastExecutionReport
}
```

---

## Key design boundary

`AgentLoop`, all `UITool` implementations, `BedrockAgentClient`, and `OllamaAgentClient` **do not import XCTest**. They interact with the app exclusively through `ActionExecutorProtocol`. Only `UIXCuteAgent`, `XCUIActionExecutor`, `AccessibilityCapture`, and `ScreenshotCapture` are wrapped in `#if canImport(XCTest)`.

This boundary makes the entire agent logic unit-testable without a device or simulator using `MockActionExecutor` and `MockBedrockClient`.
