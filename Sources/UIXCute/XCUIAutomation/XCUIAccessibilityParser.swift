#if canImport(XCTest)
import XCTest

/// Converts XCUIApplication's debug description into a concise, LLM-friendly text format.
enum XCUIAccessibilityParser {
    /// Returns a filtered, line-oriented representation of the element hierarchy.
    static func parse(application: XCUIApplication) -> String {
        let raw = application.debugDescription
        return compactDescription(raw)
    }

    // Strips Xcode's verbose header lines and normalises whitespace.
    private static func compactDescription(_ raw: String) -> String {
        let lines = raw.components(separatedBy: .newlines)
        let filtered = lines
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .filter { !$0.hasPrefix("Attributes:") }
            .filter { !$0.hasPrefix("Element subtree:") }
            .map { line -> String in
                // Normalise leading spaces to two-space indentation increments
                let trimmed = line
                let leading = line.prefix(while: { $0 == " " }).count
                let indent = String(repeating: "  ", count: leading / 4)
                return indent + trimmed.trimmingCharacters(in: .whitespaces)
            }
        return filtered.joined(separator: "\n")
    }
}
#endif
