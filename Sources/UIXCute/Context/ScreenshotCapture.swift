#if canImport(XCTest)
import XCTest
import Foundation

@MainActor
enum ScreenshotCapture {
    static func captureBase64() -> String? {
        let screenshot = XCUIScreen.main.screenshot()
        let imageData = screenshot.pngRepresentation
        return imageData.base64EncodedString()
    }
}
#endif
