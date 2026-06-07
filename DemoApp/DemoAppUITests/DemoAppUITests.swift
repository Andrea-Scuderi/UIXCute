import XCTest
import UIXCute

// ─── Setup ────────────────────────────────────────────────────────────────────
// 1. Add UIXCute as a local package dependency to the DemoAppUITests target:
//    File › Add Package Dependencies → select the local UIXCute package → add to DemoAppUITests.
//
// 2. Set the following environment variables on the Test action of this scheme:
//    Product › Scheme › Edit Scheme → Test → Arguments → Environment Variables
//
//    BEDROCK_API_KEY          your-api-key        (required)
//    BEDROCK_MODEL_ID         us.anthropic.claude-haiku-4-5-20251001-v1:0  (or omit for default)
//    AWS_REGION               us-east-1           (or omit for default)
//
//    AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY are only needed when not using BEDROCK_API_KEY.
// ─────────────────────────────────────────────────────────────────────────────

@MainActor
final class DemoAppUITests: XCTestCase {

    let backend = AgentBackend.ollama(baseURL: URL(string: "http://127.0.0.1:11434")!, model: "gemma4")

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
        try await step(agent, "Tap on Wireless Headphones and add it to the cart, then go back")
        try await step(agent, "Tap on Bluetooth Speaker and add it to the cart, then go back")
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
        try await step(agent, "Tap Sign Out")
        try await assert(agent, "The login screen is shown")
    }

    func testTrackOrderRequestsLocationAndShowsMap() async throws {
        let app = launchedApp()
        let agent = UIXCuteAgent(app: app, configuration: defaultConfig, backend: backend)
        try await step(agent, #"Log in with email "user@example.com" and password "password123""#)
        try await step(agent, "Navigate to the Profile tab")
        try await step(agent, "Tap Track Order")
        // Step 1: tap the in-app button (it IS in the tree).
        try await step(agent, "Tap the Allow Location Access button")
        // Step 2: the SpringBoard location permission alert is now on screen.
        // The app's accessibility tree still shows the underlying app elements (including
        // allow_location_button), but they cannot be tapped — the alert intercepts all touches.
        // The alert's own buttons are NOT in the tree. tapScreenFallback is the only option.
        try await step(agent, """
            A system iOS location permission alert is now covering the screen.
            The accessibility tree still shows app elements beneath it — ignore them,
            they cannot be tapped while the alert is visible.
            The alert buttons are NOT in the tree.
            Use tapScreenFallback to tap "Allow Once"
            (roughly x=0.5, y=0.5 on the alert).
        """)
        try await assert(agent, "A map is visible showing the delivery location")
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
