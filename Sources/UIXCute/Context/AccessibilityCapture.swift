#if canImport(XCTest)
import XCTest
import Foundation

@MainActor
enum AccessibilityCapture {
    static func capture(from app: XCUIApplication) -> String {
        XCUIAccessibilityParser.parse(application: app)
    }
}
#endif
