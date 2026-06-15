# Ollama Setup

UIXCute supports local LLM inference via [Ollama](https://ollama.com) as an alternative to AWS Bedrock — no AWS account required.

← [Back to README](../README.md)

---

## Prerequisites

Install Ollama and start the server:

```bash
brew install ollama      # macOS
ollama serve             # binds to 127.0.0.1:11434
```

Then pull a model:

```bash
ollama pull llama3.2          # fast text-only model (recommended starting point)
ollama pull qwen3:8b          # strong reasoning, text-only
ollama pull llava             # vision-capable
ollama pull qwen2.5vl         # vision-capable, strong on UI screenshots
ollama pull gemma3:12b        # vision-capable
ollama pull gemma4            # vision-capable, best overall for UIXCute
```

---

## Vision support

| Model | Vision (screenshots) | Notes |
|---|---|---|
| `llava`, `llava-llama3` | ✓ | Classic vision models |
| `qwen2.5vl` | ✓ | Strong on UI screenshots |
| `llama3.2-vision` | ✓ | |
| `gemma3:12b` | ✓ | Downsamples to ~896 px internally |
| `gemma4` | ✓ | Best overall — strong reasoning and vision |
| `llama3.2`, `qwen3:8b` | ✗ | Use `.accessibilityTree` perception mode |

For text-only models set `perceptionMode: .accessibilityTree` (the default) — sending screenshots will fail or be ignored. For vision models, `.screenshotFallback` or `.screenshotAndAccessibilityTree` work well.

---

## Usage

Pass a `.ollama` backend when creating the agent:

```swift
import XCTest
import UIXCute

class LoginUITests: XCTestCase {
    func testLogin() async throws {
        let app = XCUIApplication()
        app.launch()

        // Text-only model — accessibility tree only
        let agent = UIXCuteAgent(app: app, backend: .ollama(config: OllamaConfig(model: "llama3.2")))
        try await agent.run(goal: "Log in with email user@example.com and password secret123")
    }
}
```

```swift
// Vision model — accessibility tree + screenshot
let config = UIXCuteConfiguration(perceptionMode: .screenshotFallback)
let agent = UIXCuteAgent(
    app: app,
    configuration: config,
    backend: .ollama(config: OllamaConfig(model: "qwen2.5vl"))
)
```

The default `baseURL` is `http://127.0.0.1:11434`. Use an explicit IPv4 address — on macOS `localhost` resolves to `::1` (IPv6) first, which fails when Ollama is only bound to IPv4. Override it when Ollama runs on a different host:

```swift
let agent = UIXCuteAgent(
    app: app,
    backend: .ollama(config: OllamaConfig(
        model: "llama3.2",
        baseURL: URL(string: "http://192.168.1.10:11434")!
    ))
)
```

---

## Info.plist for simulator targets

UI test targets that connect to Ollama over plain HTTP need App Transport Security relaxed. Add the following to your **UI test target's** `Info.plist` (not the app's):

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
</dict>
```

---

## Perception mode guidance

| Model type | Recommended `perceptionMode` |
|---|---|
| Text-only (`llama3.2`, `qwen3:8b`) | `.accessibilityTree` *(default)* |
| Vision (`llava`, `qwen2.5vl`, `gemma3:12b`, `gemma4`) | `.screenshotFallback` |
| Vision (always want both) | `.screenshotAndAccessibilityTree` |

`.screenshotFallback` is the safest choice for vision models: it uses the accessibility tree when it is non-empty (fast and cheap) and falls back to a screenshot only when the tree is empty (WebViews, game scenes, canvas views).

---

## Tips

- Small text-only models (7–8 B parameters) work best with short, specific goals and step-by-step mode rather than long autonomous scenarios.
- If the model loops or gets confused, reduce context by breaking the goal into multiple `step(_:)` calls with a shared agent instance.
- `maxSteps` may need to be increased for longer flows on smaller models — they sometimes take more steps to complete the same goal as a large model.
