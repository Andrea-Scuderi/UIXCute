#if canImport(XCTest)
import XCTest
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
enum ScreenshotCapture {
    /// Captures the screen as a base64-encoded PNG.
    ///
    /// - Parameter maxDimension: When non-nil, the screenshot is downscaled so its longer edge is
    ///   at most this many pixels before encoding. Full-resolution Retina PNGs are large and slow
    ///   to send, and vision models downsample internally anyway (gemma ≈ 896px), so trimming here
    ///   cuts token cost and latency with little or no accuracy loss. Falls back to full resolution
    ///   if downscaling fails.
    static func captureBase64(maxDimension: Int? = nil) -> String? {
        let data = XCUIScreen.main.screenshot().pngRepresentation
        guard let maxDimension else { return data.base64EncodedString() }
        return (downscaledPNG(data, maxPixelSize: maxDimension) ?? data).base64EncodedString()
    }

    /// Downscales a PNG so its longer edge is at most `maxPixelSize`, using ImageIO so it works on
    /// every Apple platform without UIKit/AppKit. Never upscales; returns nil on failure.
    private static func downscaledPNG(_ data: Data, maxPixelSize: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, thumbnail, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
#endif
