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

UIXCute is a Swift Package SDK that enables **agentic UI testing** in Xcode. A natural-language prompt describes a test goal; the SDK drives XCUIAutomation through an AI agent loop that supports multiple LLM backends (AWS Bedrock and local Ollama models).

### Folder structure

```
Sources/UIXCute/
├── Agent/
│   ├── AgentBackend.swift           # public enum: .bedrock(config:) | .ollama(config:); BedrockConfig; OllamaConfig
│   ├── AgentExecutionReport.swift   # ToolExecutionStep + AgentExecutionReport — QE audit trail
│   ├── AgentLoop.swift              # actor — agentic loop, XCTest-free; conforms to AgentLoopProtocol
│   ├── AgentLoopProtocol.swift      # actor protocol: run/step/assert + lastExecutionReport
│   └── UIXCuteAgent.swift           # public entry point, XCTest-only
├── Bedrock/
│   ├── AgentStopReason.swift        # enum mapping LLM stop reasons
│   ├── AgentTurnResult.swift        # struct returned by LLMClientProtocol.converse
│   ├── BedrockAgentClient.swift     # concrete soto v7 implementation of LLMClientProtocol
│   ├── BedrockClientError.swift     # Bedrock-specific error cases
│   ├── BedrockClientProtocol.swift  # deprecated typealias → LLMClientProtocol
│   ├── BedrockMessageConversions.swift  # Soto-specific conversion extensions (toBedrockMessage, toContentBlock)
│   ├── ConversationMessage.swift    # role + [MessageContent]
│   ├── MessageContent.swift         # content-block enum
│   └── ToolCall.swift               # tool invocation from model response
├── Context/
│   ├── AccessibilityCapture.swift   # XCTest-only — reads XCUI accessibility tree
│   ├── ScreenshotCapture.swift      # XCTest-only — captures PNG screenshot
│   └── UIContext.swift              # value type: accessibilityTree? + screenshotBase64?
├── Ollama/
│   ├── OllamaAgentClient.swift      # URLSession-based LLMClientProtocol impl for Ollama
│   └── OllamaClientError.swift      # Ollama-specific error cases
├── Tools/
│   ├── ActionExecutorProtocol.swift # DIP boundary — all UI actions go through here
│   ├── GetContextTool.swift         # tool type (not registered — context is auto-appended); capture UI state
│   ├── ScrollDirection.swift        # enum: up/down/left/right
│   ├── ScrollTool.swift             # tool: scroll screen (no id) or a container (id); merges old swipe+scroll
│   ├── SwipeDirection.swift         # enum: up/down/left/right (used by ScrollTool's screen-swipe path)
│   ├── TapTool.swift                # tool: tap an element
│   ├── TerminateTool.swift          # tool: end the agent loop (success or failure)
│   ├── ToolDefinition.swift         # name + description + JSON Schema
│   ├── ToolExecutionResult.swift    # .success([MessageContent]) | .terminate(…)
│   ├── TypeTextTool.swift           # tool: type text into a field
│   ├── UITool.swift                 # protocol every tool conforms to (ISP)
│   └── WaitForElementTool.swift     # tool: poll until element appears
├── XCUIAutomation/
│   ├── XCUIAccessibilityParser.swift  # XCTest-only — walks XCUI tree to text
│   └── XCUIActionExecutor.swift       # XCTest-only — implements ActionExecutorProtocol
├── PerceptionMode.swift             # enum: accessibilityTree / screenshotOnly / …
├── UIXCute.swift                    # re-exports, public API surface
├── UIXCuteConfiguration.swift       # value type: timeouts, perceptionMode (backend config moved to BedrockConfig/OllamaConfig)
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
│   └── MockBedrockClient.swift      # test double for LLMClientProtocol
├── Ollama/
│   └── OllamaAgentClientTests.swift # 13 tests using MockURLProtocol; @Suite(.serialized)
├── Tools/
│   ├── ScrollToolTests.swift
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
| **O**pen/Closed | New tools are added by creating a new `UITool` conformance — `AgentLoop` and `ActionExecutorProtocol` are not modified. New LLM backends implement `LLMClientProtocol` without touching `AgentLoop` |
| **L**iskov Substitution | `MockActionExecutor` and `MockBedrockClient` are drop-in replacements in tests; `BedrockAgentClient` and `OllamaAgentClient` are interchangeable via `LLMClientProtocol` |
| **I**nterface Segregation | `UITool` (tool execution), `ActionExecutorProtocol` (UI actions), `LLMClientProtocol` (LLM comms), and `AgentLoopProtocol` (loop lifecycle) are four narrow protocols — no fat interfaces |
| **D**ependency Inversion | `AgentLoop` depends on `LLMClientProtocol` and `ActionExecutorProtocol`, never on concrete types; `UIXCuteAgent` depends on `AgentLoopProtocol`, never on `AgentLoop` directly |

### Backend selection

`UIXCuteAgent` accepts an optional `backend:` parameter:

```swift
// Default — AWS Bedrock
let agent = UIXCuteAgent(app: app)
let agent = UIXCuteAgent(app: app, configuration: config)

// Bedrock with explicit model and region
let agent = UIXCuteAgent(app: app, backend: .bedrock(config: BedrockConfig(
    modelId: "us.anthropic.claude-sonnet-4-6",
    region: "eu-west-1"
)))

// Local Ollama — text model (default config)
let agent = UIXCuteAgent(app: app, backend: .ollama(config: OllamaConfig(model: "llama3.2")))

// Local Ollama — small model with tuned config
let agent = UIXCuteAgent(app: app, backend: .ollama(config: OllamaConfig(
    model: "qwen3:8b",
    numCtx: 32768,
    temperature: 0,
    keepAlive: "10m"
)))
```

`AgentBackend` cases:
- `.bedrock(config:)` — `BedrockConfig` resolves `modelId` and `region` at init time: explicit value → env var (`BEDROCK_MODEL_ID` / `AWS_REGION`) → built-in default. `BedrockConfig()` with no arguments uses env vars or defaults.
- `.ollama(config:)` — `OllamaConfig` holds all connection and inference settings. `model` is required; `baseURL` defaults to `http://127.0.0.1:11434` (explicit IPv4 avoids macOS IPv6-first resolution).

**`OllamaConfig`** — all Ollama settings in one struct:

| Field | Default | Purpose |
|---|---|---|
| `model` | *(required)* | Model tag, e.g. `"llama3.2"` or `"qwen3:8b"`. |
| `baseURL` | `http://127.0.0.1:11434` | Ollama server URL. |
| `numCtx` | `16384` | Context window size. Set to match the model's actual context window. Silent truncation occurs if the conversation exceeds this. |
| `temperature` | `0` | Sampling temperature. `0` = deterministic (greedy), best for tool-calling tasks. |
| `keepAlive` | `"10m"` | How long Ollama keeps the model loaded between requests. Prevents cold-start latency between steps. |

**Vision support by backend:**

| Backend | Vision (screenshot modes) |
|---|---|
| Bedrock (Claude 3+, Nova) | ✓ |
| Ollama `llava`, `llava-llama3`, `qwen2.5vl`, `llama3.2-vision`, `gemma3:12b` | ✓ |
| Ollama `llama3.2`, `qwen3:8b`, and most text-only models | ✗ — use `.accessibilityTree` perception mode |

**Screenshot downscaling** — when a perception mode captures a screenshot, `ScreenshotCapture.captureBase64(maxDimension:)` downscales it (via ImageIO, so no UIKit/AppKit dependency) so its longer edge is at most `UIXCuteConfiguration.screenshotMaxDimension` (default 1024; `nil` = full resolution). Local vision models downsample internally anyway (gemma ≈ 896px), so this cuts token cost and latency with little accuracy loss. Threaded through `XCUIActionExecutor`.

To use vision (e.g. so a gemma vision model can see a modal the accessibility tree describes poorly), set `perceptionMode: .screenshotAndAccessibilityTree` (or `.screenshotFallback`) and use a vision-capable model. Note `tap` still targets elements by identifier/label from the tree — vision aids the model's *reasoning*, not pixel-level tapping.

### Execution flow

```
UIXCuteAgent (public, XCTest-only)
  └── any AgentLoopProtocol  ←── AgentLoop (default), or custom implementation
        ├── captures UIContext via ActionExecutorProtocol
        │     └── UIContext { accessibilityTree?, screenshotBase64? }
        ├── builds [MessageContent] via userContent(header:context:)
        │     └── .text(goal + accessibility tree)  +  .image(base64:) if screenshot present
        ├── trims stale context via historyDroppingStaleContext()
        │     ├── droppingStaleScreenshots + droppingStaleAccessibilityTrees:
        │     │   keep only the most recent .image block AND the most recent "## Accessibility Tree"
        │     │   section; older ones become placeholder text (keeps token cost O(n), not O(n²))
        │     │   (.screenshotFallback: fallback decision made in XCUIActionExecutor, not here)
        │     └── cappingHistory: drops middle message-pairs beyond maxHistoryMessagePairs (nil = no cap)
        │         first (goal) message is always kept; elided middle → single placeholder user message
        ├── sends conversation + tool definitions to LLMClientProtocol
        │     ├── BedrockAgentClient  — translates to Bedrock Converse API (soto v7)
        │     └── OllamaAgentClient  — translates to Ollama /api/chat (URLSession, no extra deps)
        ├── receives AgentTurnResult (text + []ToolCall)
        ├── dispatches each ToolCall to a UITool implementation
        │     ├── UITool returns ToolExecutionResult.success([MessageContent])
        │     ├── xcuiError (element not found) → corrective text result, not a throw; consecutive
        │     │   failures beyond maxConsecutiveToolFailures throw consecutiveToolFailuresExceeded
        │     ├── repeated-action guard: same (name + input) as last real success → warning prepended
        │     │   "You already performed this exact action — move to the next part of the goal."
        │     └── step-budget guard: ≤ 25% of maxSteps remaining → "Only N steps remain" prepended
        ├── auto-appends fresh UIContext to every action's tool result (freshContextBlocks)
        │     └── so the model observes the post-action screen without calling getContext
        │         tree truncated to maxAccessibilityTreeLines before appending (nil = no limit)
        └── loops until terminate tool is called or limits hit

Registered tools (what the model sees): tap, typeText, scroll, waitForElement, terminate.
getContext exists as a type but is NOT registered — context is auto-appended after each action.
```

### Execution report

`run(goal:)`, `step(_:)`, `step(_:expecting:)`, and `assert(_:)` are all `@discardableResult` and return `AgentExecutionReport`. The report is built by `AgentLoop` regardless of success or failure and stored in `AgentLoop.lastExecutionReport` (a `private(set)` actor property exposed via `UIXCuteAgent.lastExecutionReport`).

`step(_:expecting:)` injects an explicit success criterion into the turn header so the model uses that as the sole success condition rather than its own heuristic. Useful when a button navigates away (so the element disappears post-tap) or when the post-action screen name differs from what a small model expects.

```swift
// Step with explicit success criterion — avoids post-navigation hallucination
try await agent.step("Tap Sign Out", expecting: "The login screen is visible")
```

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
    public let totalTokenUsage: TokenUsage?  // nil for Bedrock; populated by OllamaAgentClient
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

`AgentLoop`, all `UITool` implementations, `BedrockAgentClient`, and `OllamaAgentClient` **do not import XCTest**. They interact with the app exclusively through `ActionExecutorProtocol`. Only `UIXCuteAgent`, `XCUIActionExecutor`, `AccessibilityCapture`, and `ScreenshotCapture` are wrapped in `#if canImport(XCTest)`.

This boundary means the agent logic is unit-testable without a device or simulator — use `MockActionExecutor` and `MockBedrockClient` from `Tests/UIXCuteTests/Mocks/`.

### LLMClientProtocol

`LLMClientProtocol` is the shared contract for all LLM backends (`BedrockClientProtocol` is a deprecated typealias kept for source compatibility):

```swift
public protocol LLMClientProtocol: Sendable {
    func converse(
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition]
    ) async throws -> AgentTurnResult
}
```

`ConversationMessage` and `MessageContent` are backend-agnostic. Soto-specific conversions (`toBedrockMessage`, `toContentBlock`) live in `BedrockMessageConversions.swift` and are never imported by shared types or `OllamaAgentClient`.

### Ollama message translation

`OllamaAgentClient` translates the internal message format to Ollama's `/api/chat` REST API:

- System prompt → first message `{ role: "system" }`
- `.user` messages with `.text`/`.image` blocks → `{ role: "user", images: [...] }`
- `.user` messages with `.toolResult` blocks → one `{ role: "tool", tool_call_id: id }` **per block** (Ollama requires separate messages; Bedrock uses a single user message with multiple content blocks)
- `.assistant` messages with `.toolUse` blocks → `{ role: "assistant", tool_calls: [...] }`
- Tool call IDs: generated as `UUID().uuidString` at parse time (Ollama responses carry no IDs); the same ID is placed in both `ToolCall.id` and the `.toolUse` content block for round-trip consistency
- `done_reason: "tool_calls"` → `.toolUse`, `"stop"` → `.endTurn`, else → `.other`

### AgentLoopProtocol

`AgentLoopProtocol` allows `UIXCuteAgent` to hold any conforming actor, enabling custom loop implementations beyond the built-in `AgentLoop`:

```swift
public protocol AgentLoopProtocol: Actor {
    var lastExecutionReport: AgentExecutionReport? { get }
    func run(goal: String) async throws -> AgentExecutionReport
    func step(_ instruction: String) async throws -> AgentExecutionReport
    func assert(_ condition: String) async throws -> AgentExecutionReport
}
```

To add a new backend, implement `LLMClientProtocol` and add a case to `AgentBackend`. To replace the entire loop (e.g. for a model with native tool-calling like Apple Foundation Models), implement `AgentLoopProtocol` directly and inject it into `UIXCuteAgent`.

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

**Context trimming** — `historyDroppingStaleContext()` composes three module-level free functions (testable without the actor), called by `AgentLoop` before every `converse` request:
- `droppingStaleScreenshots(from:)` — walks `history` front-to-back and replaces every `.image` block except the last with `.text("[screenshot replaced by latest]")`.
- `droppingStaleAccessibilityTrees(from:)` — replaces every `## Accessibility Tree` section except the last with a placeholder, preserving any text before the marker (e.g. the goal header). Detected via the shared `accessibilityTreeMarker` constant.
- `cappingHistory(_:maxMessagePairs:)` — when `UIXCuteConfiguration.maxHistoryMessagePairs` is set, keeps the first (goal) message and the N most recent assistant↔tool-result pairs; older middle messages are replaced with a single `cappedHistoryPlaceholder` user message. `nil` = no cap (default).

All three scan top-level blocks and blocks nested inside `.toolResult`. This keeps screenshot **and** accessibility-tree token cost O(n) instead of O(n²) across steps — the key fix for small text-only models, whose context the auto-appended trees would otherwise blow up.

**Tree truncation** — `UIContext.truncatingTree(maxLines:)` returns a copy of the context with the accessibility tree trimmed to `maxLines` lines, appending a `"… N more lines truncated"` marker. Applied in `freshContextBlocks()` and `userContent(header:context:)` using `UIXCuteConfiguration.maxAccessibilityTreeLines` (nil = no limit, default).

**Auto-context** — after every non-`getContext` action tool returns `.success`, `AgentLoop` appends fresh `UIContext.contentBlocks()` to that tool's `toolResult` (see `freshContextBlocks`). The model therefore observes the post-action screen without spending a turn on `getContext`, which is why `getContext` is no longer registered. The auto-appended blocks are NOT included in the execution report's `resultSummary` (that is computed from the original tool result).

**Settle before capture** — `XCUIActionExecutor.captureContext` first calls `waitForUISettle()`, which waits for the UI to stop changing before snapshotting. XCUITest's automatic idle synchronization (built into `snapshot()`) already waits for the main run loop to quiesce; `waitForUISettle` layers a stability check on top — it polls the accessibility tree every 0.1s and returns as soon as two consecutive snapshots match, catching in-flight animations (navigation pushes, sheet presentations) that idle sync alone misses. A static screen costs one poll interval; the wait is bounded by `UIXCuteConfiguration.captureSettleTimeout` (default 1.0s, `0` disables it). This matters most now that auto-context captures synchronously right after an action, instead of after an LLM round-trip that used to let the UI settle incidentally.

### iOS system alerts (SpringBoard)

iOS permission prompts (location, camera, photos, notifications) are rendered by **SpringBoard** (`com.apple.springboard`), a separate process — their buttons ("Allow Once", "Allow While Using App", "Don't Allow") never appear in the app-under-test's accessibility tree, and the app elements that *are* in the tree can't be tapped while the alert intercepts touches. `XCUIActionExecutor` handles this **automatically and entirely within the XCTest-only layer** — no new `ActionExecutorProtocol` method, no new tool, no `AgentLoop` flow change:

- **Detection** — `activeSystemAlert()` returns `springboard.alerts.firstMatch` when it `.exists` (a synchronous check, not `waitForExistence`, so it adds no per-capture latency). The SpringBoard proxy is built once and cached on the MainActor (`cachedSpringboard`), so runs that never hit an alert don't spin it up.
- **Surfacing** — when an alert is active, `captureContext` appends a `## System Alert (SpringBoard)` section to the captured tree via `appendingSystemAlertSection(to:)`, listing the alert's tappable buttons (parsed by the new `XCUIAccessibilityParser.parse(element:)`, which formats a single element's subtree identically to the app tree). The section lives *inside* the accessibility-tree text block, so stale-context trimming (`accessibilityTreeMarker`) collapses old copies for free. It works in `.accessibilityTree` mode (**no vision model needed**) and still surfaces button labels under `.screenshotOnly`.
- **Tap routing** — `tap(...)` falls back to `findInSystemAlert(identifier:label:)` when the app tree has no matching element, locating the button inside the SpringBoard alert by `identifier` then `label` and tapping it there. The app path stays the default; SpringBoard is consulted only on a miss.
- **Model guidance** — the `AgentLoop` system prompt tells the model that when a `## System Alert (SpringBoard)` section appears, only its listed buttons are tappable; it taps the right one by `label` to proceed.

The net effect: the agent grants/dismisses a system permission alert just by tapping a button label (e.g. `step(agent, #"Tap "Allow Once" to grant location access"#)`), with no screen coordinates and no vision. See `DemoAppUITests.testTrackOrderRequestsLocationAndShowsMap`.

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

Soto conversion extensions (`toBedrockMessage`, `toContentBlock`, `anyToAWSDoc`) live in `BedrockMessageConversions.swift` and are not visible outside the Bedrock layer.

### Adding a new tool

1. Create `Sources/UIXCute/Tools/MyTool.swift` conforming to `UITool`.
2. Implement `definition: ToolDefinition` (name, description, JSON Schema dict) and `execute(input:executor:)`.
   - Return `ToolExecutionResult.success([MessageContent])` — wrap plain strings in `[.text("...")]`.
   - Return `ToolExecutionResult.success([.text(...), .image(base64: ...)])` if the result includes a screenshot.
3. Register it in `AgentLoop.init` alongside the existing tools.
4. Add the corresponding action to `ActionExecutorProtocol` and `XCUIActionExecutor`.
5. Add a test file at `Tests/UIXCuteTests/Tools/MyToolTests.swift`.

### Adding a new LLM backend

1. Create `Sources/UIXCute/MyBackend/MyBackendAgentClient.swift` conforming to `LLMClientProtocol`.
2. Implement `converse(system:messages:tools:) -> AgentTurnResult`, translating `[ConversationMessage]` and `[ToolDefinition]` to the backend's wire format.
3. Add a case to `AgentBackend` in `Sources/UIXCute/Agent/AgentBackend.swift`.
4. Dispatch the new case in `UIXCuteAgent.init(app:configuration:backend:)`.
5. Add tests at `Tests/UIXCuteTests/MyBackend/MyBackendAgentClientTests.swift` — use `MockURLProtocol` (or equivalent) and wrap in `@Suite(.serialized)` if tests share global mock state.

### AWS credentials and model selection

**AWS credentials** — the SDK delegates to soto's default credential chain: `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` environment variables, then `~/.aws/credentials`, then IAM instance metadata. Set the env vars in the Xcode scheme for local development.

`BedrockAgentClient.init` reads these additional environment variables directly (not via the credential chain):

| Variable | Default | Purpose |
|---|---|---|
| `AWS_REGION` | `us-east-1` | AWS region for the Bedrock endpoint |
| `BEDROCK_MODEL_ID` | `us.anthropic.claude-haiku-4-5-20251001-v1:0` | Bedrock model ID for inference |
| `BEDROCK_API_KEY` | *(unset)* | Sets `Authorization: Bearer <key>` via `.empty` credential provider + header middleware; also enables `retryPolicy: .exponential()` |

**Region resolution order (inside `BedrockConfig.init`):** explicit `region` argument → `AWS_REGION` env var → `"us-east-1"`.

**Model resolution order (inside `BedrockConfig.init`):** explicit `modelId` argument → `BEDROCK_MODEL_ID` env var → `"us.anthropic.claude-haiku-4-5-20251001-v1:0"`.

Both values are resolved eagerly at `BedrockConfig` construction time and stored as non-optional `String` properties. `BedrockAgentClient.init(config:)` uses them directly without further env-var lookups.

### Ollama setup

```bash
ollama serve              # start the server (binds to 127.0.0.1:11434)
ollama pull llama3.2      # pull a text model
ollama pull llava         # pull a vision-capable model
ollama pull qwen3:8b      # recommended small text model for UIXCute
```

The default `baseURL` is `http://127.0.0.1:11434` (explicit IPv4). On macOS, `localhost` resolves to `::1` (IPv6) first, which fails if Ollama is only bound to IPv4.

For UI test targets that connect to Ollama over plain HTTP, add `NSAllowsLocalNetworking = true` under `NSAppTransportSecurity` in the test target's `Info.plist`.

### Recipe for small local models

Small models (≤ 8B parameters: `qwen3:8b`, `llama3.2`, `gemma3:4b`) need tighter guardrails than large cloud models. Use this configuration as a starting point:

```swift
let config = UIXCuteConfiguration(
    maxSteps: 40,
    perceptionMode: .accessibilityTree,       // no screenshots — small models rarely benefit
    screenshotMaxDimension: nil,              // irrelevant when not capturing screenshots
    maxConsecutiveToolFailures: 3,            // abort after 3 back-to-back bad taps (default)
    maxAccessibilityTreeLines: 300,           // trim very deep trees to ~300 lines
    maxHistoryMessagePairs: 15,               // cap history at 15 assistant↔result pairs
)

let agent = UIXCuteAgent(
    app: app,
    configuration: config,
    backend: .ollama(config: OllamaConfig(
        model: "qwen3:8b",
        numCtx: 32768,    // match or exceed the model's advertised context window
        temperature: 0,   // deterministic output — critical for tool-calling reliability
        keepAlive: "10m"  // keep model loaded across steps to avoid cold-start latency
    ))
)
```

**Why each knob matters for small models:**

| Knob | Why it matters |
|---|---|
| `perceptionMode: .accessibilityTree` | Small text-only models ignore screenshots; sending them inflates tokens and adds latency |
| `maxAccessibilityTreeLines: 300` | Deep trees (~500+ lines) eat the context window before the model sees tool results |
| `maxHistoryMessagePairs: 15` | Long conversations push early context out of the `num_ctx` window, causing silent truncation by Ollama |
| `OllamaConfig.numCtx` | Must be set explicitly — Ollama's default (often 2048) silently truncates long conversations |
| `OllamaConfig.temperature: 0` | Greedy sampling makes tool-call argument formatting consistent; non-zero temp causes JSON/schema drift |
| `maxConsecutiveToolFailures: 3` | Prevents the model from looping on a hallucinated element until `maxSteps` kills the run |

**Use `step(_:expecting:)` for navigation steps:** when a button navigates away and therefore disappears from the next screen, small models may misread this as failure. Provide the expected post-action state explicitly:

```swift
// Without expecting: model sees Sign Out gone, reports failure
try await agent.step("Tap Sign Out")

// With expecting: model judges against the stated criterion instead
try await agent.step("Tap Sign Out", expecting: "The login screen is visible")
```

### Swift 6 / concurrency notes

- The package runs in strict Swift 6 mode (`swiftLanguageModes: [.v6]`).
- `ToolDefinition` and `ToolCall` are `@unchecked Sendable` because their `[String: Any]` fields are compile-time constants / short-lived call arguments — never mutated after init.
- All XCUIElement interactions in `XCUIActionExecutor` are dispatched via `MainActor`.
- `OllamaAgentClient` is `final` with `let` stored properties — `Sendable` conformance is synthesised automatically.
- Tests that share global `MockURLProtocol` state must use `@Suite(.serialized)` to prevent parallel test interference.
