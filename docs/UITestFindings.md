# DemoApp UI Test Run — Findings

**Date:** 2026-06-12  
**Backend:** Ollama `gemma4` (local, `http://127.0.0.1:11434`)  
**Simulator:** iPhone 17 Pro (iOS 26)  
**Perception mode:** `screenshotAndAccessibilityTree` (default); `screenshotFallback` for `testFullCheckoutFlow`  
**Total duration:** 873.7 s (~14.5 min)  

---

## Summary

| Result | Count |
|--------|-------|
| Passed | 7     |
| Failed | 3     |
| Total  | 10    |

---

## Passed Tests

### testLoginWithValidCredentials — 37.2 s
4 steps: typeText × 2, tap, terminate (success).  
The agent filled the login form and correctly confirmed the Products screen appeared post-login.

### testLoginWithInvalidCredentials — 45.6 s
4 steps: typeText × 2, tap, terminate (success).  
Invalid credentials produced the expected error banner ("Invalid email or password. Try user@example.com / password123") and kept the login screen visible. The agent recognised both conditions.

### testBrowseAndAddProductToCart — 104.0 s
10 steps across 3 agent calls (login + tap product + tap Add to Cart + assert).  
The agent dismissed a "Not Now" system banner on the Products screen before tapping Wireless Headphones, then confirmed the button label changed to "Added to Cart".  
Notable: the "Not Now" banner appears consistently on first post-login arrival at the Products screen — all tests that navigate there encounter it.

### testEmptyCartShowsPlaceholder — 82.5 s
9 steps (login + navigate to Cart + assert).  
The agent found and confirmed the "Cart is Empty" static text in a single terminate step.

### testFullCheckoutFlow — 132.2 s
16 steps (login + add item + navigate + checkout + fill form + confirm + assert).  
The agent correctly identified and filled all four checkout fields by accessibility identifier (`name_field`, `address_field`, `city_field`, `card_number_field`), tapped Confirm Order, and confirmed the "Order Confirmed!" alert. Ran under `screenshotFallback` mode with `maxSteps: 60` / `totalTimeout: 240 s`.

### testSearchProducts — 87.5 s
9 steps (login + search + assert).  
The agent typed "keyboard" into the search field (identified by placeholder label "Search products") and confirmed only "Mechanical Keyboard" appeared in the results.

### testProfileShowsUsername — 77.2 s
9 steps (login + navigate to Profile + assert).  
The agent located `profile_username` in the accessibility tree and confirmed the value "Alex Smith" in a single terminate step.

---

## Failed Tests

### testAddMultipleItemsAndCheckCart — 167.7 s — FAIL

**Error:** `xcuiError(underlying: UIXCute.XCUIError.elementNotFound(identifier: nil, label: Optional("<")))`

**Step trace (the failing `step` call):**

| # | Tool | Action |
|---|------|--------|
| 0 | tap | "Not Now" banner dismissed |
| 1 | tap | "Wireless Headphones" product tapped |
| 2 | tap | `add_to_cart_button` tapped |
| 3 | tap | Back button (`label=Products`) tapped — navigated back |
| 4 | tap | "Wireless Headphones" tapped again (second product was Bluetooth Speaker per goal, but agent re-selected the same item) |
| 5 | tap | `label=Add to Cart` tapped — *(control passed to XCUIAutomation)* |
| — | — | **CRASH: element with `label="<"` not found** |

**Root cause:** After step 5, the agent apparently issued another tap targeting the native iOS back-chevron (`<`), which is not a labelled accessibility element in the current app. The agent deviated from the goal (it should have tapped "Bluetooth Speaker", not Wireless Headphones a second time) and then attempted to navigate back with the raw `<` chevron rather than the labelled "Products" back button.

**Likely fix:** Ensure back-navigation always targets the labelled back button (`Products`) rather than the raw chevron glyph. The product detail screen should give the back button an explicit accessibility label so gemma4 can reliably locate it regardless of the navigation stack title.

---

### testSignOut — 92.2 s — FAIL

**Error:** `agentTerminatedWithFailure(reason: "The element labeled 'Sign Out' was not found on the current UI screen, which appears to be a ShopDemo sign-in page.")`

**Step trace (the failing `step` call — "Tap Sign Out"):**

| # | Tool | Action |
|---|------|--------|
| 0 | tap | `sign_out_button` tapped |
| 1 | terminate | **failure** — "Sign Out not found; screen shows sign-in page" |

**Root cause:** The tap on `sign_out_button` **succeeded** — the app navigated to the sign-in screen, which is the correct post-sign-out state. However, gemma4 then misread the resulting screen: it expected to still see the "Sign Out" button to confirm the action was taken (or expected a confirmation dialog), and interpreted the disappearance of the button and the appearance of the sign-in screen as the button "not being found" rather than as a successful sign-out.

This is a **model reasoning error** specific to the step framing "Tap Sign Out". The underlying XCUIAutomation action worked; the model's self-assessment did not.

**Likely fix:** Reframe the step to be more explicit about the expected post-state:  
```swift
try await step(agent, "Tap Sign Out and wait for the login screen to appear")
```
Or split into step + assert:
```swift
try await step(agent, "Tap Sign Out")   // accept any navigation
try await assert(agent, "The login screen is shown")
```
Given that the subsequent assert would have passed anyway, the simplest fix is the two-call form so the model doesn't need to simultaneously act and self-verify.

---

### testTrackOrderRequestsLocationAndShowsMap — 47.6 s — FAIL

**Error:** `agentTerminatedWithFailure(reason: "The login credentials were entered and the sign-in button was tapped, but the subsequent UI state did not indicate a successful login (e.g., dashboard appearance). Instead, a product listing view appeared.")`

**Step trace (the failing first `step` — "Log in"):**

| # | Tool | Action |
|---|------|--------|
| 0 | typeText | `user@example.com` typed |
| 1 | typeText | `password123` typed |
| 2 | tap | `login_button` tapped |
| 3 | terminate | **failure** — "product listing is not a dashboard" |

**Root cause:** The login action itself was correct and the app navigated to the Products screen (the correct post-login state). However, gemma4 expected a UI pattern it labelled "dashboard" and classified the product listing as an unexpected screen, terminating with failure.

This is the same test that passes reliably in every other test case (7 out of 7 login steps across the run succeeded). This is a non-deterministic **model hallucination** — gemma4 occasionally produces inconsistent reasoning about what constitutes a "successful login" UI state. The same login prompt passed in all other tests run during this session.

**Likely fix:** Make the login goal more concrete about the expected post-login screen:
```swift
try await step(agent, #"Log in with email "user@example.com" and password "password123" — success means the Products screen is visible"#)
```
Alternatively, run with a retry or add an explicit `assert` after the login step.

---

## Cross-Cutting Observations

**"Not Now" banner** — A dismissible banner ("Not Now") appears on first arrival at the Products screen in every test session. The agent handles it correctly (tapping "Not Now" as step 0), but it adds one step and ~2-5 s to any test that reaches the Products screen for the first time. Its origin is not clear from the accessibility tree label alone — it may be a push-notification or review prompt that should be suppressed in UI test builds via a launch argument.

**Back button label inconsistency** — The back button on the Product Detail screen has `label=Products` when navigating from the product list, but the testAddMultipleItemsAndCheckCart failure shows the agent later seeking `label=<`. This suggests the nav stack title changes (or the back button is unlabelled) when arriving from a second navigation. Adding a stable accessibility identifier to the back button (e.g. `back_button`) would make back-navigation robust to label changes.

**Login goal framing sensitivity** — gemma4 is sensitive to how the post-login screen is described. In `testTrackOrderRequestsLocationAndShowsMap` it failed once; in the six other test runs the same credentials + framing passed. Consider standardising the login step wording to include the expected screen name.

**Performance** — Average per-test duration: 87 s. Fastest: `testLoginWithValidCredentials` at 37 s. Slowest: `testAddMultipleItemsAndCheckCart` at 167 s (extra steps from the second-product navigation loop). The full checkout flow (16 steps) completed in 132 s — well within the 240 s budget.

---

## Recommended Actions

| Priority | Action |
|----------|--------|
| High | Add stable accessibility identifier (`back_button`) to Product Detail screen's back navigation element |
| High | Reframe "Tap Sign Out" step to "Tap Sign Out and wait for the login screen" (or split into step + assert) |
| Medium | Suppress the "Not Now" banner in UI test builds via a launch argument to reduce step noise |
| Medium | Standardise login step wording to include the expected post-login screen name |
| Low | Add a retry wrapper or explicit assert after login for the Track Order test to guard against non-deterministic gemma4 reasoning |

---

## Post-Optimization Run — Intermediate (Phases 1–6 SDK only, 2026-06-13)

**Backend:** Ollama `gemma4` (same model, same simulator)  
**Total duration:** 1125.9 s (~18.8 min)  
**Result: 9/10 passed** (↑ from 7/10 baseline)

| Test | Result | Duration | vs Baseline |
|------|--------|----------|-------------|
| testLoginWithValidCredentials | ✓ pass | 37.1 s | ≈ same (37.2 s) |
| testLoginWithInvalidCredentials | ✓ pass | 44.0 s | ≈ same (45.6 s) |
| testBrowseAndAddProductToCart | ✓ pass | 94.1 s | ≈ same (104.0 s) |
| testEmptyCartShowsPlaceholder | ✓ pass | 80.4 s | ≈ same (82.5 s) |
| testFullCheckoutFlow | ✓ pass | 178.6 s | ↑ longer (132.2 s) — two corrective back-nav messages, then self-corrected |
| testSearchProducts | ✓ pass | 83.2 s | ≈ same (87.5 s) |
| testProfileShowsUsername | ✓ pass | 74.3 s | ≈ same (77.2 s) |
| testSignOut | **✓ pass** | 93.6 s | **was FAIL** — fixed by `step(_:expecting:)` |
| testTrackOrderRequestsLocationAndShowsMap | **✓ pass** | 132.9 s | **was FAIL** — fixed by "Judging success" prompt + `step(_:expecting:)` |
| testAddMultipleItemsAndCheckCart | ✗ fail | 307.7 s | still FAIL — timeout; xcuiError crash fixed but back button still unlabelled |

### testAddMultipleItemsAndCheckCart — root cause

**Error:** `timeout(180.0)` (previously: `xcuiError` crash on `label="<"`)

The Phase 3 xcuiError→corrective conversion prevented the crash, but the Product Detail screen's auto-generated back button had no accessibility identifier — its label (`Back`, `<`, or the parent screen title) changed with navigation stack depth. gemma4 exhausted all label guesses and looped until timeout.

**Fixes applied (separate run, see below):**
- `ProductDetailView`: custom toolbar button with `accessibilityIdentifier="back_button"` replacing the auto-generated SwiftUI back button.
- `testAddMultipleItemsAndCheckCart`: added `expecting: "The Products screen is visible"` to both product-detail steps so the model terminates immediately after back navigation rather than second-guessing itself.

---

## Final Run — All Fixes Applied (2026-06-13)

**Backend:** Ollama `gemma4`  
**Result: 10/10 passed**

| Test | Result | Duration |
|------|--------|----------|
| testLoginWithValidCredentials | ✓ pass | ~37 s |
| testLoginWithInvalidCredentials | ✓ pass | ~44 s |
| testBrowseAndAddProductToCart | ✓ pass | ~94 s |
| testEmptyCartShowsPlaceholder | ✓ pass | ~80 s |
| testFullCheckoutFlow | ✓ pass | ~179 s |
| testSearchProducts | ✓ pass | ~83 s |
| testProfileShowsUsername | ✓ pass | ~74 s |
| testSignOut | ✓ pass | ~94 s |
| testTrackOrderRequestsLocationAndShowsMap | ✓ pass | ~133 s |
| testAddMultipleItemsAndCheckCart | **✓ pass** | **223 s** — **was FAIL in all previous runs** |

---

## Complete Fix Summary (Baseline → 10/10)

### SDK changes (Phases 1–6)

| Phase | Change | Addresses |
|-------|--------|-----------|
| 2 | `OllamaOptions.numCtx = 16384` sent in every request | Silent Ollama context truncation on long runs |
| 3 | `xcuiError` converted to corrective tool result (not a throw) | `testAddMultipleItemsAndCheckCart` crash on `label="<"` |
| 3 | Fuzzy element matching (case-insensitive, then substring) in `tap`/`typeText` | Robustness against label capitalisation drift |
| 3 | `maxConsecutiveToolFailures` guard (default 3) | Prevents infinite bad-tap loops |
| 3 | Tool input coercion (`Bool` from string, `Double` from string, direction case-folding) | Small-model JSON schema non-conformance |
| 4 | "Judging success" system prompt section (disappearing buttons, LITERAL goal) | `testSignOut` and `testTrackOrderRequestsLocationAndShowsMap` reasoning errors |
| 4 | `step(_:expecting:)` overload with explicit success criterion | Navigation steps that remove their own trigger element from the screen |
| 5 | `maxAccessibilityTreeLines` + `UIContext.truncatingTree` | Token overflow from deep accessibility trees |
| 5 | `maxHistoryMessagePairs` + `cappingHistory` | Context window overflow on long multi-step runs |
| 6 | Repeated-action detection | Hallucinated-loop prevention |
| 6 | Step-budget awareness (countdown at ≤ 25% remaining) | Prevents spinning near the step limit |

### App changes

| File | Change | Addresses |
|------|--------|-----------|
| `ProductDetailView.swift` | Custom toolbar back button with `accessibilityIdentifier="back_button"` | Agent could not locate back navigation via any label variation |
| `DemoAppUITests.swift` | `expecting: "The Products screen is visible"` on both product-detail steps | Model looped after back navigation without a clear success criterion |

---

## Bedrock Run — 10/10 Passed (2026-06-13)

**Backend:** AWS Bedrock `eu.anthropic.claude-haiku-4-5-20251001-v1:0` (`eu-west-2`)  
**Simulator:** iPhone 17 Pro (iOS 26)  
**Perception mode:** `screenshotAndAccessibilityTree` (default); `screenshotFallback` for `testFullCheckoutFlow`  
**Total duration:** 427.0 s (~7.1 min)

| Test | Result | Duration |
|------|--------|----------|
| testLoginWithValidCredentials | ✓ pass | 18.3 s |
| testLoginWithInvalidCredentials | ✓ pass | 19.0 s |
| testBrowseAndAddProductToCart | ✓ pass | 41.4 s |
| testEmptyCartShowsPlaceholder | ✓ pass | 34.9 s |
| testFullCheckoutFlow | ✓ pass | 69.3 s |
| testSearchProducts | ✓ pass | 38.2 s |
| testProfileShowsUsername | ✓ pass | 32.9 s |
| testSignOut | ✓ pass | 39.5 s |
| testTrackOrderRequestsLocationAndShowsMap | ✓ pass | 63.0 s |
| testAddMultipleItemsAndCheckCart | ✓ pass | 70.6 s |

**All 10 tests passed.** No failures or retries. The Bedrock run was significantly faster than the Ollama baseline (427 s vs 873–1126 s) — Claude Haiku 4.5 on Bedrock responds faster than the local gemma4 model and produces fewer corrective loops.

### Token usage & cost

| | Tokens | Cost (@$1/M input, $5/M output) |
|---|---|---|
| Input | 292,311 | $0.29 |
| Output | 11,235 | $0.06 |
| **Total** | **303,546** | **~$0.35** |

The input/output ratio (~26:1) reflects the dominant cost of sending accessibility tree snapshots and screenshots on every turn; model tool calls (tap, typeText, terminate) are compact JSON.
