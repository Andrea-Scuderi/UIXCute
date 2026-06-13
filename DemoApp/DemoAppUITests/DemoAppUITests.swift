import XCTest
import UIXCute

// ─── Setup ────────────────────────────────────────────────────────────────────
// 1. Add UIXCute as a local package dependency to the DemoAppUITests target:
//    File › Add Package Dependencies → select the local UIXCute package → add to DemoAppUITests.
//
// 2. Supply your Bedrock API key — pick one approach:
//
//    a) .env file (recommended for make ui-test / CI):
//       Create <repo-root>/.env containing:
//         BEDROCK_API_KEY=your-api-key
//       The Makefile includes and exports it automatically.
//
//    b) Xcode scheme (for running directly from Xcode):
//       Product › Scheme › Edit Scheme → Test → Arguments → Environment Variables
//         BEDROCK_API_KEY   your-api-key
//
//    BEDROCK_MODEL_ID and AWS_REGION are already set in DemoApp.xctestplan
//    (eu.anthropic.claude-haiku-4-5-20251001-v1:0 / eu-west-2) and do not need
//    to be overridden unless you want a different model or region.
//
//    AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY are only needed when not using BEDROCK_API_KEY.
// ─────────────────────────────────────────────────────────────────────────────

@MainActor
final class DemoAppUITests: XCTestCase {

    // Default: AWS Bedrock (Claude Haiku). To switch to a local Ollama model:
    //
    //   1. Install and start Ollama:  ollama serve
    //   2. Pull a model:              ollama pull gemma4   (vision) or ollama pull qwen3:8b (text-only)
    //   3. Comment out the bedrock line below and uncomment the ollama line.
    //   4. No BEDROCK_API_KEY needed — remove the XCTSkipUnless guard or set a dummy value.
    //
    // For text-only models (qwen3:8b, llama3.2) set perceptionMode: .accessibilityTree in
    // defaultConfig and UIXCuteConfiguration.maxAccessibilityTreeLines to ~300 to stay
    // within the model's context window. See docs/SmallModelOptimizationPlan.md for details.
    let backend = AgentBackend.bedrock
    //  let backend = AgentBackend.ollama(baseURL: URL(string: "http://127.0.0.1:11434")!, model: "gemma4")   // vision-capable
    //  let backend = AgentBackend.ollama(baseURL: URL(string: "http://127.0.0.1:11434")!, model: "qwen3:8b", options: OllamaOptions(numCtx: 32768, temperature: 0))

    override func setUpWithError() throws {
        continueAfterFailure = false
        // Fail immediately with a clear message rather than a cryptic Bedrock auth error.
        let hasApiKey = ProcessInfo.processInfo.environment["BEDROCK_API_KEY"] != nil
        try XCTSkipUnless(hasApiKey,
            "Set BEDROCK_API_KEY" +
            "in the Test scheme environment variables before running UIXCute tests.")
    }

    private func launchedApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        return app
    }

    // Appends all LLM request/response pairs here for prompt-engineering review.
    // SIMULATOR_HOST_HOME is exported by the simulator runtime and points to the Mac
    // user's home directory — avoids the per-run simulator container UUID in $TMPDIR.
    private static let interactionLogURL: URL = {
        let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"]
            ?? NSHomeDirectory()
        return URL(fileURLWithPath: home)
            .appendingPathComponent("Desktop/uixcute-interactions.jsonl")
    }()

    // Default configuration used across most tests.
    private var defaultConfig: UIXCuteConfiguration {
        UIXCuteConfiguration(
            perceptionMode: .screenshotAndAccessibilityTree,
            enableLogging: true,
            logFileURL: Self.interactionLogURL
        )
    }

    // MARK: - Login

    func testLoginWithValidCredentials() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await run(agent, goal: """
            Log in using email "user@example.com" and password "password123".
            Verify the Products screen is visible after login.
        """)
    }

    func testLoginWithInvalidCredentials() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await run(agent, goal: """
            Attempt to log in with email "wrong@example.com" and password "bad".
            Verify an error message is shown and the login screen is still visible.
        """)
    }

    // MARK: - Products

    func testBrowseAndAddProductToCart() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, "Tap on the first product in the list")
        try await step(agent, "Tap the Add to Cart button")
        try await assert(agent, "The button now shows Added to Cart")
    }

    func testSearchProducts() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, #"Search for "keyboard" in the search bar"#)
        try await assert(agent, "Only keyboard-related products are shown in the list")
    }

    // MARK: - Cart & Checkout

    func testAddMultipleItemsAndCheckCart() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, "Tap on Wireless Headphones and add it to the cart, then go back",
                       expecting: "The Products screen is visible")
        try await step(agent, "Tap on Bluetooth Speaker and add it to the cart, then go back",
                       expecting: "The Products screen is visible")
        try await step(agent, "Navigate to the Cart tab")
        try await assert(agent, "The cart shows Wireless Headphones and Bluetooth Speaker with a correct total")
    }

    func testFullCheckoutFlow() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(
            app: app,
            configuration: UIXCuteConfiguration(
                maxSteps: 60,
                totalTimeout: 240,
                perceptionMode: .screenshotFallback
            ),
            backend: backend
        )
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, "Tap Wireless Headphones and add it to the cart, then go back")
        try await step(agent, "Navigate to the Cart tab")
        try await step(agent, "Tap Proceed to Checkout")
        try await step(agent, #"Fill in Full Name "Alex Smith", Street Address "123 Main St", City "New York", and Card Number "4242424242424242""#)
        try await step(agent, "Tap Confirm Order")
        try await assert(agent, "An order confirmation alert is shown")
    }

    func testEmptyCartShowsPlaceholder() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, "Navigate to the Cart tab")
        try await assert(agent, "The cart shows an empty state message")
    }

    // MARK: - Profile

    func testProfileShowsUsername() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, "Navigate to the Profile tab")
        try await assert(agent, "The profile screen shows the username Alex Smith")
    }

    func testSignOut() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, "Navigate to the Profile tab")
        try await step(agent, "Tap Sign Out", expecting: "The login screen is visible")
    }

    func testTrackOrderRequestsLocationAndShowsMap() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, "Navigate to the Profile tab")
        try await step(agent, "Tap Track Order")
        try await step(agent, #"Tap the Allow Location Access button, Allow Once"#, expecting: "A map is visible showing the delivery location")
    }

    // MARK: - Agent helpers

    private func run(_ agent: UIXCuteAgent, goal: String) async throws {
        do {
            let report = try await agent.run(goal: goal)
            attachReport(report)
        } catch {
            if let report = await agent.lastExecutionReport { attachReport(report) }
            throw error
        }
    }

    private func step(_ agent: UIXCuteAgent, _ instruction: String) async throws {
        do {
            let report = try await agent.step(instruction)
            attachReport(report)
        } catch {
            if let report = await agent.lastExecutionReport { attachReport(report) }
            throw error
        }
    }

    private func step(_ agent: UIXCuteAgent, _ instruction: String, expecting: String) async throws {
        do {
            let report = try await agent.step(instruction, expecting: expecting)
            attachReport(report)
        } catch {
            if let report = await agent.lastExecutionReport { attachReport(report) }
            throw error
        }
    }

    private func assert(_ agent: UIXCuteAgent, _ condition: String) async throws {
        do {
            let report = try await agent.assert(condition)
            attachReport(report)
        } catch {
            if let report = await agent.lastExecutionReport { attachReport(report) }
            throw error
        }
    }

    // MARK: - Report formatting

    private func attachReport(_ report: AgentExecutionReport) {
        let text = formatReport(report)
        print(text, separator: " ", terminator: "\n")
        let attachment = XCTAttachment(string: text)
        attachment.name = reportTitle(report)
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func reportTitle(_ report: AgentExecutionReport) -> String {
        let prefix = report.goal.prefix(60).replacingOccurrences(of: "\n", with: " ")
        switch report.outcome {
        case .success: return "✓ \(prefix)"
        case .failure: return "✗ \(prefix)"
        }
    }

    private func formatReport(_ report: AgentExecutionReport) -> String {
        let outcomeLabel: String
        switch report.outcome {
        case .success(let reason): outcomeLabel = "success — \(reason)"
        case .failure(let reason): outcomeLabel = "failure — \(reason)"
        }
        var lines: [String] = [
            "Goal:     \(report.goal.trimmingCharacters(in: .whitespacesAndNewlines))",
            "Outcome:  \(outcomeLabel)",
            "Duration: \(String(format: "%.2f", report.duration))s",
            "Steps:    \(report.steps.count)",
            "",
        ]
        for step in report.steps {
            lines.append("[\(step.stepIndex)] \(step.toolName)")
            for (key, value) in step.input.sorted(by: { $0.key < $1.key }) {
                lines.append("    \(key): \(value)")
            }
            lines.append("    → \(step.resultSummary)")
        }
        return lines.joined(separator: "\n")
    }
}
