# UIXCute

An SDK for **agentic UI testing** in Xcode. Describe what a test should accomplish in plain English — UIXCute drives your app using XCUIAutomation, powered by an AI agent running on AWS Bedrock.

```swift
func testCheckout() async throws {
    let app = XCUIApplication()
    app.launch()

    try await UIXCuteAgent(app: app).run(goal: """
        Add the first item to the cart, proceed to checkout,
        fill in the shipping address, and verify the order summary is shown.
    """)
}
```

## How it works

Each call to `run(goal:)` or `step(_:)` enters an agentic loop:

1. UIXCute captures the current UI state (accessibility tree and/or screenshot).
2. It sends the state, the goal, and a set of available tools to the Bedrock model.  
   Screenshots are delivered as native vision content blocks — the model sees the actual PNG image, not a text description.
3. The model responds with tool calls — `tap`, `typeText`, `scroll`, etc.
4. UIXCute executes those calls via XCUIAutomation and feeds the results back.
5. The loop continues until the model calls `terminate(success:)` or a limit is hit.

When screenshots are enabled, only the **most recent screenshot** is included in each Bedrock request. Older screenshots are replaced with a `[screenshot replaced by latest]` placeholder so the full action history is preserved without quadratic token growth.

## Requirements

- Xcode 16+ with Swift 6.3
- An AWS account with access to Amazon Bedrock and the Anthropic Claude model family enabled in your chosen region
- Add UIXCute as a dependency to your **UI test target** (not the app target)

## Installation

In `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/andreascuderi/UIXCute", from: "1.0.0"),
],
targets: [
    .testTarget(
        name: "MyAppUITests",
        dependencies: ["UIXCute"]
    ),
]
```

Or in Xcode: **File › Add Package Dependencies**, search for the repository URL, then add UIXCute to your UI test target.

## AWS credentials

UIXCute uses the standard AWS credential chain — no configuration code required:

| Method | How |
|---|---|
| Environment variables | Set `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION` in your Xcode scheme (**Product › Scheme › Edit Scheme › Run › Environment Variables**) |
| Credentials file | `~/.aws/credentials` with a `[default]` profile |
| IAM role | Instance metadata — works automatically on EC2 or GitHub Actions with OIDC |

Two additional environment variables control SDK behaviour:

| Variable | Default | Purpose |
|---|---|---|
| `BEDROCK_MODEL_ID` | `us.anthropic.claude-haiku-4-5-20251001-v1:0` | Bedrock model to use for inference |
| `BEDROCK_API_KEY` | *(unset)* | Sets `Authorization: Bearer <key>` on every request, used instead of AWS credential signing |

The model defaults to `us.anthropic.claude-haiku-4-5-20251001-v1:0`. Override it by setting `BEDROCK_MODEL_ID` in your Xcode scheme. The region defaults to `us-east-1` and can be overridden via `AWS_REGION` or `UIXCuteConfiguration.region`.

## Usage

### Autonomous mode

Provide a single goal. The agent plans and executes all steps on its own.

```swift
import XCTest
import UIXCute

class LoginUITests: XCTestCase {
    func testLogin() async throws {
        let app = XCUIApplication()
        app.launch()

        try await UIXCuteAgent(app: app).run(goal: """
            Log in with email user@example.com and password secret123.
            Verify the home screen is shown after login.
        """)
    }
}
```

### Step-by-step mode

Drive the agent one instruction at a time. Use `assert(_:)` for explicit checkpoints.

```swift
func testLoginStepByStep() async throws {
    let app = XCUIApplication()
    app.launch()

    let agent = UIXCuteAgent(app: app)
    try await agent.step("Tap the Email text field and type user@example.com")
    try await agent.step("Tap the Password field and type secret123")
    try await agent.step("Tap the Log In button")
    try await agent.assert("The home screen is visible with a welcome message")
}
```

Step-by-step agents share conversation history across calls, so each step knows what happened before.

### Configuration

```swift
let config = UIXCuteConfiguration(
    modelId: "us.anthropic.claude-sonnet-4-5-20251001-v1:0", // override model
    region: "eu-west-1",                                      // override AWS region
    maxSteps: 60,                                             // max agent loop iterations
    stepTimeout: 10,                                          // seconds per XCUI action
    totalTimeout: 300,                                        // total wall-clock budget
    perceptionMode: .screenshotAndAccessibilityTree           // highest fidelity
)

let agent = UIXCuteAgent(app: app, configuration: config)
```

The model is resolved in this order: `UIXCuteConfiguration.modelId` → `BEDROCK_MODEL_ID` environment variable → `us.anthropic.claude-haiku-4-5-20251001-v1:0`.

#### Perception modes

| Mode | What the model sees | Token cost |
|---|---|---|
| `.accessibilityTree` *(default)* | Element hierarchy as text | Low |
| `.screenshotOnly` | PNG screenshot (latest only per request) | Medium |
| `.screenshotAndAccessibilityTree` | Both (latest screenshot only per request) | High |
| `.screenshotFallback` | Accessibility tree when available; screenshot only when the tree is empty | Low → Medium |

`.screenshotFallback` is the recommended mode for apps with a mix of standard and custom-rendered views — most screens are handled cheaply via the accessibility tree, and only screens where the tree is empty (canvas views, game scenes, WebViews) incur a screenshot. Only the most recent screenshot is sent on each Bedrock request; earlier ones are replaced with a text placeholder to keep costs linear with step count.

#### Model selection

Set `BEDROCK_MODEL_ID` in your Xcode scheme to any Bedrock model ID. Recommended choices:

| `BEDROCK_MODEL_ID` value | Best for |
|---|---|
| `us.anthropic.claude-haiku-4-5-20251001-v1:0` *(default)* | Fast, cost-effective flows |
| `us.anthropic.claude-sonnet-4-5-20251001-v1:0` | Complex or visual-heavy flows |
| `us.anthropic.claude-opus-4-5-20251001-v1:0` | Longest, most ambiguous scenarios |

Screenshot-based perception modes (`.screenshotOnly`, `.screenshotAndAccessibilityTree`, `.screenshotFallback`) require a model with vision support — Claude 3+ and Amazon Nova models all qualify.

## Error handling

All failures throw `UIXCuteError`:

```swift
do {
    try await agent.run(goal: "Complete the onboarding flow")
} catch UIXCuteError.assertionFailed(let reason) {
    // A condition checked by assert(_:) was not met
} catch UIXCuteError.agentTerminatedWithFailure(let reason) {
    // The agent decided it could not complete the goal
} catch UIXCuteError.timeout(let seconds) {
    // Exceeded totalTimeout
} catch UIXCuteError.maxStepsExceeded(let steps) {
    // Exceeded maxSteps — try increasing it or simplifying the goal
}
```

## Tips for writing good goals

- **Be specific about the end state**, not just the steps: *"verify the confirmation banner is visible"* is better than *"tap submit"*.
- **One scenario per `run(goal:)` call** — the agent has full context of all its prior actions within that call.
- **Use step-by-step mode** when you need guaranteed checkpoints between actions.
- **Start with `.accessibilityTree`** (the default). Use `.screenshotFallback` for apps with mixed standard and custom views — it uses the tree when available and falls back to a screenshot only when the tree is empty. Use `.screenshotAndAccessibilityTree` only when you always need both.
- If the agent keeps getting lost, increase `maxSteps` or break the goal into multiple `step(_:)` calls.

## Architecture overview

```
UIXCuteAgent          ← public entry point (#if canImport(XCTest))
  └── AgentLoop       ← agentic loop, XCTest-free, protocol-driven
        ├── BedrockAgentClient   ← SotoBedrockRuntime Converse API
        ├── UITool implementations (tap, typeText, swipe, scroll, …)
        └── ActionExecutorProtocol
              └── XCUIActionExecutor  ← live XCUI calls (MainActor)
```

`AgentLoop` and all tool implementations depend only on `ActionExecutorProtocol`, making them unit-testable without a simulator via `MockActionExecutor`.

## License

Apache License 2.0
