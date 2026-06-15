# AWS Bedrock Setup

This guide covers credential configuration, model selection, and CI/CD setup for UIXCute's default AWS Bedrock backend.

← [Back to README](../README.md)

---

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

The model defaults to `us.anthropic.claude-haiku-4-5-20251001-v1:0`. Override it by setting `BEDROCK_MODEL_ID` in your Xcode scheme, or pass an explicit `modelId` to `BedrockConfig`. The region defaults to `us-east-1` and can be overridden via `AWS_REGION` or a `BedrockConfig(region:)` argument.

### Why prefer `BEDROCK_API_KEY` over standard AWS credentials

For local development and CI jobs that only call Bedrock, a `BEDROCK_API_KEY` is the simpler and safer option:

| | `BEDROCK_API_KEY` | Standard AWS credentials |
|---|---|---|
| **Setup** | One variable, generate from the Bedrock console in seconds | Three variables (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`) + SigV4 signing |
| **Scope** | Bedrock only (`bedrock:CallWithBearerToken`) | All services the IAM identity can access |
| **Lifetime** | Short-term keys expire in ≤ 12 hours | Long-lived until explicitly rotated |
| **Revocation** | Deactivate/delete from the Bedrock console, or deny `bedrock:CallWithBearerToken` via IAM policy | Must find the key ID in IAM and deactivate it there |

**Two key types** are available:

- **Short-term** (recommended for production) — tied to your IAM session, expires in ≤ 12 hours. Generate from the Bedrock console under **API keys › Short-term API keys**.
- **Long-term** (exploration only) — configurable expiration, backed by a scoped IAM user. Generate via the console or with `aws iam create-service-specific-credential --service-name bedrock.amazonaws.com`.

When to keep standard AWS credentials: if you already have an IAM role assumed automatically (EC2, ECS, GitHub Actions OIDC), the default credential chain picks it up with zero config. Prefer that path when the same identity also accesses other AWS services.

---

## Setting environment variables via XCTestPlan

An `.xctestplan` file is committed to source control alongside your test target and is the recommended way to share non-secret configuration (region, model ID) across the team and CI, without relying on each developer's local Xcode scheme.

### Create or open the test plan

1. In Xcode, choose **Product › Test Plan › New Test Plan** (or open an existing `.xctestplan` file).
2. Select the test plan in the Project navigator, then open the **Configurations** tab.
3. Under the configuration you want to edit, expand **Environment Variables** and add the keys you need.

The `.xctestplan` file stores them in `configurations[].options.environmentVariableEntries`. Use it for non-secret configuration like `BEDROCK_MODEL_ID`:

```json
{
  "configurations": [
    {
      "id": "YOUR-UUID",
      "name": "UIXCute",
      "options": {
        "environmentVariableEntries": [
          { "key": "BEDROCK_MODEL_ID", "value": "us.anthropic.claude-haiku-4-5-20251001-v1:0" }
        ]
      }
    }
  ],
  "testTargets": [
    {
      "target": {
        "containerPath": "container:MyApp.xcodeproj",
        "identifier": "MyAppUITests",
        "name": "MyAppUITests"
      }
    }
  ],
  "version": 1
}
```

### Keep secrets out of the test plan

**Do not put `BEDROCK_API_KEY` in the `.xctestplan` file** — it is committed to source control.

Instead, inject it at runtime:

**Xcode scheme (local development):** Add it in **Product › Scheme › Edit Scheme › Test › Environment Variables**. These are stored in `.xcscheme` files which are typically gitignored.

**Local `.env` file:** Create a `.env` file in the repo root (add it to `.gitignore`) and source it before running `xcodebuild`:

```sh
# .env
BEDROCK_API_KEY=your-key-here
```

```sh
source .env && xcodebuild test \
  -project DemoApp/DemoApp.xcodeproj \
  -scheme DemoApp \
  -testPlan DemoApp \
  -only-testing DemoAppUITests \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
  BEDROCK_API_KEY=${BEDROCK_API_KEY}
```

**CI (GitHub Actions, Xcode Cloud, etc.):** Pass it on the `xcodebuild` command line:

```sh
xcodebuild test \
  -project DemoApp/DemoApp.xcodeproj \
  -scheme DemoApp \
  -testPlan DemoApp \
  -only-testing DemoAppUITests \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
  BEDROCK_API_KEY=${BEDROCK_API_KEY}
```

Values supplied this way override those defined in the test plan, so `BEDROCK_MODEL_ID` and `AWS_REGION` set in `DemoApp.xctestplan` are still used for keys that are not overridden.

---

## Model selection

Set `BEDROCK_MODEL_ID` in your Xcode scheme to any Bedrock model ID. Recommended choices:

| `BEDROCK_MODEL_ID` value | Best for |
|---|---|
| `us.anthropic.claude-haiku-4-5-20251001-v1:0` *(default)* | Fast, cost-effective flows |
| `us.anthropic.claude-sonnet-4-6-v1:0` | Complex or visual-heavy flows |
| `us.anthropic.claude-opus-4-8-v1:0` | Longest, most ambiguous scenarios |
| `us.anthropic.claude-fable-5-v1:0` | Maximum capability — highest cost |

Screenshot-based perception modes (`.screenshotOnly`, `.screenshotAndAccessibilityTree`, `.screenshotFallback`) require a model with vision support — Claude 3+ and Amazon Nova models all qualify.
