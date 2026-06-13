#if canImport(XCTest)
import XCTest
import Foundation

/// Executes tool actions on a live XCUIApplication.
/// All XCUI calls must happen on the MainActor (XCTest requirement).
final class XCUIActionExecutor: ActionExecutorProtocol, @unchecked Sendable {
    private let app: XCUIApplication
    private let stepTimeout: TimeInterval
    private let settleTimeout: TimeInterval
    private let screenshotMaxDimension: Int?

    /// Cached SpringBoard handle, used to detect and tap iOS system permission alerts (location,
    /// camera, notifications, …). These alerts live in a separate process and never appear in
    /// the app's own accessibility tree. Built on first use (see `springboard`) so runs that
    /// never hit an alert don't spin up a second app proxy. Only touched on the MainActor.
    private var cachedSpringboard: XCUIApplication?

    /// Set to `true` by `captureContext` whenever the last snapshot included an active
    /// SpringBoard alert section. `tap()` consults this before falling back to the SpringBoard
    /// path — if the model was never told an alert was present, the fallback is skipped and the
    /// normal "element not found" error is thrown instead, preventing a silent wrong-tap on an
    /// unrelated alert button. Only read/written on the MainActor.
    private var lastCaptureHadSystemAlert: Bool = false

    @MainActor
    private var springboard: XCUIApplication {
        if let cachedSpringboard { return cachedSpringboard }
        let proxy = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        cachedSpringboard = proxy
        return proxy
    }

    /// Interval between stability checks while waiting for the UI to settle.
    private static let settlePollInterval: TimeInterval = 0.1

    init(
        app: XCUIApplication,
        stepTimeout: TimeInterval,
        settleTimeout: TimeInterval = 1.0,
        screenshotMaxDimension: Int? = 1024
    ) {
        self.app = app
        self.stepTimeout = stepTimeout
        self.settleTimeout = settleTimeout
        self.screenshotMaxDimension = screenshotMaxDimension
    }

    // MARK: - ActionExecutorProtocol

    func tap(identifier: String?, label: String?, elementType: String?) async throws {
        try await MainActor.run {
            let element = findElement(identifier: identifier, label: label, elementType: elementType)
            if element.waitForExistence(timeout: stepTimeout) {
                element.tap()
                return
            }
            // Fuzzy label fallback: case-insensitive exact then substring match.
            if let lbl = label, let fuzzy = findElementFuzzyLabel(lbl, elementType: elementType) {
                fuzzy.tap()
                return
            }
            // The app tree has no such element. Fall back to SpringBoard only when the last
            // captured context already showed a system alert — i.e. the model was explicitly
            // told about it and likely intended to tap one of its buttons. Without this guard
            // an unrelated alert on screen could be silently dismissed instead of the missing
            // app element producing the expected "element not found" error.
            if lastCaptureHadSystemAlert,
               let alertButton = findInSystemAlert(identifier: identifier, label: label) {
                alertButton.tap()
                return
            }
            throw UIXCuteError.xcuiError(underlying: XCUIError.elementNotFound(identifier: identifier, label: label))
        }
    }

    func typeText(_ text: String, identifier: String?, label: String?, clearFirst: Bool) async throws {
        try await MainActor.run {
            let element = findElement(identifier: identifier, label: label, elementType: "textField")
            if element.waitForExistence(timeout: stepTimeout) {
                element.tap()
                if clearFirst { element.clearText() }
                element.typeText(text)
                return
            }
            // Fuzzy label fallback for text fields.
            if let lbl = label, let fuzzy = findElementFuzzyLabel(lbl, elementType: "textField") {
                fuzzy.tap()
                if clearFirst { fuzzy.clearText() }
                fuzzy.typeText(text)
                return
            }
            throw UIXCuteError.xcuiError(underlying: XCUIError.elementNotFound(identifier: identifier, label: label))
        }
    }

    func swipe(direction: SwipeDirection, identifier: String?) async throws {
        await MainActor.run {
            let target: XCUIElement = identifier.flatMap { resolveElement(identifier: $0) } ?? app
            switch direction {
            case .up:    target.swipeUp()
            case .down:  target.swipeDown()
            case .left:  target.swipeLeft()
            case .right: target.swipeRight()
            }
        }
    }

    func scroll(direction: ScrollDirection, identifier: String?) async throws {
        try await MainActor.run {
            if let id = identifier {
                guard let el = resolveElement(identifier: id) else {
                    throw UIXCuteError.xcuiError(underlying: XCUIError.elementNotFound(identifier: id, label: nil))
                }
                switch direction {
                case .up:    el.swipeUp()
                case .down:  el.swipeDown()
                case .left:  el.swipeLeft()
                case .right: el.swipeRight()
                }
            } else {
                let target = app.scrollViews.firstMatch
                switch direction {
                case .up:    target.swipeUp()
                case .down:  target.swipeDown()
                case .left:  target.swipeLeft()
                case .right: target.swipeRight()
                }
            }
        }
    }

    func waitForElement(identifier: String?, label: String?, timeout: TimeInterval) async throws -> Bool {
        await MainActor.run {
            let element = findElement(identifier: identifier, label: label, elementType: nil)
            return element.waitForExistence(timeout: timeout)
        }
    }

    func captureContext(perceptionMode: PerceptionMode) async throws -> UIContext {
        await waitForUISettle(perceptionMode: perceptionMode)
        return await MainActor.run {
            let tree: String?
            let screenshot: String?

            switch perceptionMode {
            case .accessibilityTree:
                tree = AccessibilityCapture.capture(from: app)
                screenshot = nil
            case .screenshotOnly:
                tree = nil
                screenshot = ScreenshotCapture.captureBase64(maxDimension: screenshotMaxDimension)
            case .screenshotAndAccessibilityTree:
                tree = AccessibilityCapture.capture(from: app)
                screenshot = ScreenshotCapture.captureBase64(maxDimension: screenshotMaxDimension)
            case .screenshotFallback:
                let captured = AccessibilityCapture.capture(from: app)
                if captured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    tree = nil
                    screenshot = ScreenshotCapture.captureBase64(maxDimension: screenshotMaxDimension)
                } else {
                    tree = captured
                    screenshot = nil
                }
            }

            // Surface any active SpringBoard system alert (permission prompts, etc.) so the
            // model can see and tap its buttons by label. The alert's buttons never appear in
            // the app's own tree; the app elements that *are* in `tree` can't be tapped while
            // the alert is up, so we mark the alert section as the only tappable region.
            // Record whether an alert was present so tap() can guard its SpringBoard fallback.
            let activeAlert = activeSystemAlert()
            lastCaptureHadSystemAlert = activeAlert != nil
            // Only merge the alert section into the tree when a tree is present. When tree is nil
            // (e.g. .screenshotOnly), a vision model observes the alert in the screenshot;
            // introducing a text block would break the no-text contract of that perception mode.
            let mergedTree: String?
            if let tree {
                mergedTree = appendingSystemAlertSection(to: tree, alert: activeAlert)
            } else {
                mergedTree = nil
            }

            return UIContext(accessibilityTree: mergedTree, screenshotBase64: screenshot)
        }
    }

    /// If `alert` is non-nil, returns `tree` with a clearly delimited
    /// `## System Alert (SpringBoard)` section appended (listing the alert's tappable buttons).
    /// Returns `tree` unchanged when `alert` is nil. Returns `nil` when `tree` is `nil`
    /// (callers must not invoke this when no tree is available).
    @MainActor
    private func appendingSystemAlertSection(to tree: String?, alert: XCUIElement?) -> String? {
        guard let alert else { return tree }
        let alertTree = XCUIAccessibilityParser.parse(element: alert)
        let section = """
            \(systemAlertMarker)
            Only the buttons below are tappable right now. The app elements above are blocked by \
            this alert — tap one of these by its label to dismiss it.
            \(alertTree)
            """
        guard let tree, !tree.isEmpty else { return section }
        return tree + "\n\n" + section
    }

    /// Returns the active SpringBoard system alert element, or `nil` if none is on screen.
    /// Uses a synchronous `.exists` check (not `waitForExistence`) to keep capture latency low.
    @MainActor
    private func activeSystemAlert() -> XCUIElement? {
        let alert = springboard.alerts.firstMatch
        return alert.exists ? alert : nil
    }

    /// Looks up a button inside the active SpringBoard alert by `identifier` then `label`.
    /// Returns `nil` when no alert is present or no matching button exists.
    @MainActor
    private func findInSystemAlert(identifier: String?, label: String?) -> XCUIElement? {
        guard let alert = activeSystemAlert() else { return nil }
        if let id = identifier {
            let el = alert.descendants(matching: .any).matching(identifier: id).firstMatch
            if el.exists { return el }
        }
        if let lbl = label {
            let button = alert.buttons[lbl]
            if button.exists { return button }
            let el = alert.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", lbl))
                .firstMatch
            if el.exists { return el }
        }
        return nil
    }

    /// Waits for the UI to stop changing before the caller captures context.
    ///
    /// Compares consecutive snapshots and returns as soon as two match, so a static screen costs
    /// one poll interval. Bails after `settleTimeout`.
    ///
    /// The motion signal varies by perception mode:
    /// - `.screenshotOnly` — compares screenshots; avoids `app.snapshot()` which the caller
    ///   explicitly opted out of by choosing this mode.
    /// - All other modes — compares accessibility trees (each triggers `app.snapshot()` for free
    ///   via XCUITest idle synchronization, catching in-flight animations).
    private func waitForUISettle(perceptionMode: PerceptionMode) async {
        guard settleTimeout > 0 else { return }
        let deadline = Date().addingTimeInterval(settleTimeout)
        if perceptionMode == .screenshotOnly {
            var previous = await MainActor.run { ScreenshotCapture.captureBase64(maxDimension: screenshotMaxDimension) }
            while Date() < deadline {
                try? await Task.sleep(nanoseconds: UInt64(Self.settlePollInterval * 1_000_000_000))
                let current = await MainActor.run { ScreenshotCapture.captureBase64(maxDimension: screenshotMaxDimension) }
                if current == previous { return }
                previous = current
            }
        } else {
            var previous = await MainActor.run { AccessibilityCapture.capture(from: app) }
            while Date() < deadline {
                try? await Task.sleep(nanoseconds: UInt64(Self.settlePollInterval * 1_000_000_000))
                let current = await MainActor.run { AccessibilityCapture.capture(from: app) }
                if current == previous { return }
                previous = current
            }
        }
    }

    // MARK: - Element resolution

    @MainActor
    private func findElement(identifier: String?, label: String?, elementType: String?) -> XCUIElement {
        if let id = identifier {
            // Try specific type first, fall back to any element
            if let typeQuery = xcuiQuery(for: elementType) {
                let el = typeQuery.matching(identifier: id).firstMatch
                if el.exists { return el }
            }
            return app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        if let lbl = label {
            if let typeQuery = xcuiQuery(for: elementType) {
                let el = typeQuery[lbl]
                if el.exists { return el }
            }
            return app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", lbl))
                .firstMatch
        }
        // Type-only query
        return xcuiQuery(for: elementType)?.firstMatch ?? app.descendants(matching: .any).firstMatch
    }

    /// Progressive fuzzy label match: case-insensitive exact → case-insensitive substring.
    /// Called after the primary `findElement` + `waitForExistence` path fails, so the happy
    /// path pays no extra queries.
    @MainActor
    private func findElementFuzzyLabel(_ label: String, elementType: String?) -> XCUIElement? {
        let base = xcuiQuery(for: elementType) ?? app.descendants(matching: .any)
        // 1. Case-insensitive exact match
        let exact = base.matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
        if exact.exists { return exact }
        // 2. Case-insensitive substring (handles partial labels and ellipsis-truncated text)
        let contains = base.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
        if contains.exists { return contains }
        return nil
    }

    @MainActor
    private func resolveElement(identifier: String) -> XCUIElement? {
        let el = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        return el.exists ? el : nil
    }

    @MainActor
    private func xcuiQuery(for elementType: String?) -> XCUIElementQuery? {
        guard let t = elementType?.lowercased() else { return nil }
        switch t {
        case "button":          return app.buttons
        case "textfield":       return app.textFields
        case "securetextfield": return app.secureTextFields
        case "statictext":      return app.staticTexts
        case "cell":            return app.cells
        case "table":           return app.tables
        case "collectionview":  return app.collectionViews
        case "scrollview":      return app.scrollViews
        case "link":            return app.links
        case "image":           return app.images
        case "switch":          return app.switches
        case "slider":          return app.sliders
        case "navigationbar":   return app.navigationBars
        case "toolbar":         return app.toolbars
        case "tabbar":          return app.tabBars
        default:                return nil
        }
    }
}

// MARK: - XCUIElement helpers

private extension XCUIElement {
    /// Clears text field content by selecting all and deleting.
    func clearText() {
        guard let text = value as? String, !text.isEmpty else { return }
        tap()
        let selectAll = XCUIApplication().menuItems["Select All"]
        if selectAll.waitForExistence(timeout: 2) {
            selectAll.tap()
            typeText(XCUIKeyboardKey.delete.rawValue)
        } else {
            // Fallback: triple-tap to select all
            coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
            coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            typeText(XCUIKeyboardKey.delete.rawValue)
        }
    }
}

// MARK: - Error helpers

enum XCUIError: Error {
    case elementNotFound(identifier: String?, label: String?)
}

extension XCUIError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .elementNotFound(let id, let label):
            return "Element not found (identifier=\(id ?? "-"), label=\(label ?? "-"))"
        }
    }
}
#endif
