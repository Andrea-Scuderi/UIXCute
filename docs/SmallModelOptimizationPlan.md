# UIXCute — Small-Model Optimization Plan

**Date:** 2026-06-12
**Target:** reliable agentic UI testing on small local models via Ollama (e.g. `gemma4`, `qwen3:8b`, `llama3.2`)
**Baseline:** `DemoApp/UITestFindings.md` — gemma4 run, 7/10 tests passed, 873.7 s total

---

## 1. Problem statement

UIXCute works well on Bedrock Claude models but degrades on small local models. The
gemma4 baseline run plus a code audit of `AgentLoop`, `OllamaAgentClient`, the tool
definitions, and `XCUIAccessibilityParser` identified five concrete failure mechanisms:

| # | Failure mechanism | Evidence |
|---|---|---|
| 1 | **One bad tap kills the whole run.** `XCUIActionExecutor.tap` throws `UIXCuteError.xcuiError(elementNotFound)` and `AgentLoop.executeToolCall` re-throws every `UIXCuteError`, so a single hallucinated element aborts the test instead of giving the model a corrective turn. | `testAddMultipleItemsAndCheckCart` crashed on a hallucinated `label="<"` back button (`AgentLoop.swift:324`, `XCUIActionExecutor.swift:68`) |
| 2 | **Self-verification hallucinations.** The model misreads a *successful* post-action screen: the tapped button disappearing (because navigation succeeded) is interpreted as failure, or the model demands an imagined screen ("dashboard") that the goal never mentioned. The system prompt gives no guidance on judging success. | `testSignOut` (sign-out worked, model reported "Sign Out not found"); `testTrackOrderRequestsLocationAndShowsMap` (login worked, model rejected the Products screen as "not a dashboard") |
| 3 | **Silent context overflow at the Ollama layer.** `OllamaChatRequest` sends no `options`, so Ollama runs with its default `num_ctx` of **4096 tokens**. System prompt + tool schemas + one accessibility tree can exceed that; Ollama then silently truncates from the front, dropping the system prompt and goal. No `temperature` is set either, so tool selection is non-deterministic. | `OllamaAgentClient.swift:165-170` — request struct has only `model`, `messages`, `tools`, `stream` |
| 4 | **No token visibility.** Ollama responses carry `prompt_eval_count` / `eval_count`, but `OllamaChatResponse` does not decode them — there is no way to measure what a tree or a turn costs. | `OllamaAgentClient.swift:223-251` |
| 5 | **Brittle input and label matching.** Small models emit `"true"` as a string instead of a boolean, lowercase or near-miss labels ("Sign in" vs "Sign In"), and occasionally omit `terminate.reason` (which the schema marks required even though the code defaults it). Exact-match-only lookup and strict type casts turn these into hard failures. | Tool `execute` implementations; `XCUIActionExecutor` element queries |

What already works and must be preserved: stale-tree/screenshot trimming (O(n) context),
the merged `scroll` tool, the snapshot-based parser (no hex/frame noise), auto-appended
post-action context, screenshot downscaling, and the XCTest-free core. Nothing in this
plan changes `LLMClientProtocol`, the XCTest boundary, or Bedrock behavior.

---

## 2. Plan

### Phase 1 — Instrumentation first (know what you're optimizing)

1. Decode `prompt_eval_count` and `eval_count` in `OllamaChatResponse`.
2. Add an optional `tokenUsage: (input: Int, output: Int)?` (or a small struct) to
   `AgentTurnResult`. Bedrock can populate it later from its `usage` field; `nil` means
   the backend didn't report.
3. Surface per-turn token counts in `AgentLoop` debug logging and in the JSONL
   `logFileURL` records; add aggregate totals to `AgentExecutionReport`.
4. **Tests:** extend `OllamaAgentClientTests` with a fixture carrying the count fields;
   assert `AgentTurnResult.tokenUsage` round-trips.

**Files:** `Ollama/OllamaAgentClient.swift`, `Bedrock/AgentTurnResult.swift`,
`Agent/AgentLoop.swift`, `Agent/AgentExecutionReport.swift`

### Phase 2 — Ollama request options (highest impact, smallest change)

5. Add an `options` object to `OllamaChatRequest`:
   - `num_ctx` — default **16384** for agentic use (the single biggest fix: prevents
     silent front-truncation of the system prompt and goal)
   - `temperature` — default **0** (deterministic tool choice)
   - top-level `keep_alive` — default `"10m"` so the model is not unloaded between
     turns mid-test (eliminates per-turn reload latency)
6. Expose them via `AgentBackend.ollama(baseURL:model:options:)` using a small public
   `OllamaOptions` struct with the defaults above, threaded through `UIXCuteAgent.init`.
   Existing call sites keep compiling (new parameter defaulted).
7. **Tests:** assert the encoded request body contains `options.num_ctx`,
   `options.temperature`, and `keep_alive`; assert defaults apply when unspecified.

**Files:** `Ollama/OllamaAgentClient.swift`, `Agent/AgentBackend.swift`,
`Agent/UIXCuteAgent.swift`

### Phase 3 — Recoverable action failures (fixes failure #1)

8. In `AgentLoop.executeToolCall`, convert `UIXCuteError.xcuiError` into a **tool
   result** instead of a rethrow:
   `.success([.text("Action failed: <reason>. Re-read the UI state below and choose a different element.")])`
   — auto-context already appends the fresh tree, so the model can self-correct on the
   next turn. Other `UIXCuteError` cases (timeout, terminate) still throw.
9. Add `maxConsecutiveToolFailures: Int` (default **3**) to `UIXCuteConfiguration`;
   after N consecutive failed actions the loop throws as today, so a lost model can't
   spin forever. Counter resets on any successful action.
10. Forgiving element matching in `XCUIActionExecutor`: resolution order
    exact identifier → exact label → **case-insensitive label → label prefix/substring**
    before SpringBoard fallback / giving up. Report which match was used in the tool
    result text so the model learns the canonical label.
11. Input coercion in tools:
    - booleans: accept `"true"`/`"false"` strings (`terminate.success`, `clearFirst`)
    - numbers: accept numeric strings (`waitForElement.timeout`)
    - `scroll.direction`: case-insensitive
    - `terminate.reason`: make optional in the schema (code already defaults it;
      requiring it just gives small models one more way to emit an invalid call)
12. **Tests:** `AgentLoopTests` — failed tap → corrective tool result → model retries →
    success; N consecutive failures → throw. Per-tool coercion tests. Fuzzy-match
    coverage via `MockActionExecutor`.

**Files:** `Agent/AgentLoop.swift`, `UIXCuteConfiguration.swift`,
`XCUIAutomation/XCUIActionExecutor.swift`, `Tools/*.swift`

### Phase 4 — Prompt guidance against self-verification hallucinations (fixes failure #2)

13. Add a short **"Judging success"** section to the `AgentLoop` system prompt:
    - After tapping a button that navigates (Sign Out, Log In, Submit), that button
      will *disappear* — its disappearance plus a new screen means the action
      **succeeded**. Never report failure just because the element you tapped is gone.
    - Judge success against the literal goal text, not an imagined screen name (any
      post-login screen counts as logged in — don't demand a "dashboard").
14. Keep net prompt size roughly flat: prune the least load-bearing existing lines
    while adding the new section.
15. Optional API affordance: `step(_:expecting:)` convenience on `UIXCuteAgent`
    (default-parameter overload — no `AgentLoopProtocol` break) that appends an
    explicit success criterion to the step header. Codifies the
    "Tap Sign Out and wait for the login screen" fix from the findings doc.

**Files:** `Agent/AgentLoop.swift`, `Agent/UIXCuteAgent.swift`

### Phase 5 — Context size caps (protects the `num_ctx` budget)

16. Add `maxAccessibilityTreeLines: Int?` (default `nil` = off; recommend ~300 for
    small models) to `UIXCuteConfiguration`. Truncate at capture time with a trailing
    marker: `"… <N> more lines truncated — scroll to reveal more"`.
17. Add a history window: keep the first user message (the goal) + the last K message
    pairs; replace the elided middle with a single placeholder line. Stale-tree
    trimming already collapses the heavy blocks — this caps the long tail of small
    text turns on 20+ step runs.
18. **Tests:** implement both caps as module-level free functions (mirroring
    `droppingStaleScreenshots` / `droppingStaleAccessibilityTrees`) so they are
    unit-testable without the actor.

**Files:** `UIXCuteConfiguration.swift`, `Context/UIContext.swift` or
`XCUIAutomation/XCUIActionExecutor.swift`, `Agent/AgentLoop.swift`

### Phase 6 — Loop guards against goal drift (fixes failure #3's sibling: repetition)

19. Repeated-action detection in `AgentLoop.loop()`: if a tool call is identical
    (name + input) to the immediately preceding successful one, append a corrective
    note to its tool result: *"You already performed this exact action — do not repeat
    it; move to the next part of the goal."*
20. Step-budget awareness: once `steps` passes ~75% of `maxSteps`, prefix the next
    tool result with *"Only N steps remain — finish the goal or call terminate."*

**Files:** `Agent/AgentLoop.swift`

### Phase 7 — Validate

21. `swift build && swift test` after each phase (each phase lands green).
22. Re-run the 10-test DemoApp suite on gemma4 with the new defaults and compare
    against the baseline in `DemoApp/UITestFindings.md` (7/10, 873 s).
23. Update `CLAUDE.md` with the new config knobs and a "recipe for small models"
    section: `.accessibilityTree` perception mode, `maxAccessibilityTreeLines`,
    `OllamaOptions(numCtx:temperature:keepAlive:)`, `maxConsecutiveToolFailures`.

---

## 3. Success criteria

- `testAddMultipleItemsAndCheckCart` survives a hallucinated element: the bad tap
  becomes a corrective turn, not a crash.
- `testSignOut` and `testTrackOrderRequestsLocationAndShowsMap` pass with the new
  "Judging success" prompt section (or with `step(_:expecting:)`).
- Per-turn prompt token counts are visible in logs/report and stay under the
  configured `num_ctx` for the whole run.
- No Bedrock behavior change; `swift test` fully green throughout.
- Stretch: 10/10 DemoApp pass rate on gemma4 across 3 consecutive runs.

## 4. Ordering rationale

Phases 2 and 3 are the cheapest fixes for the worst failures (silent truncation,
run-killing taps). Phase 1 comes first only because measurement makes every later
phase verifiable. Phase 4 directly targets the two observed reasoning failures.
Phases 5–6 harden long runs. Phase 7 closes the loop against the recorded baseline.
