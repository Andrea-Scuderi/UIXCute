#if canImport(XCTest)
import XCTest

/// Converts an XCUIApplication's element hierarchy into a concise, LLM-friendly text format.
///
/// Walks the structured `XCUIElementSnapshot` tree rather than parsing `debugDescription`.
/// The snapshot exposes `identifier`, `label`, `value`, `placeholderValue`, `isEnabled`, and
/// `isSelected` directly, so we can emit exactly the fields a model needs to target an element
/// and drop the hex pointers, frames, and layout-only nodes that dominate `debugDescription`.
/// This cuts token count sharply — the main lever for reliable behaviour on small local models.
@MainActor
enum XCUIAccessibilityParser {
    /// Returns a filtered, line-oriented representation of the element hierarchy.
    /// Falls back to compacting `debugDescription` if a snapshot cannot be taken.
    static func parse(application: XCUIApplication) -> String {
        do {
            var lines: [String] = []
            try appendLines(from: application.snapshot(), depth: 0, into: &lines)
            let result = lines.joined(separator: "\n")
            return result.isEmpty ? compactDescription(application.debugDescription) : result
        } catch {
            return compactDescription(application.debugDescription)
        }
    }

    /// Returns a filtered, line-oriented representation of a single element's subtree.
    /// Used to surface a SpringBoard system-alert subtree alongside the app tree.
    /// Falls back to compacting the element's `debugDescription` if a snapshot cannot be taken.
    static func parse(element: XCUIElement) -> String {
        do {
            var lines: [String] = []
            try appendLines(from: element.snapshot(), depth: 0, into: &lines)
            let result = lines.joined(separator: "\n")
            return result.isEmpty ? compactDescription(element.debugDescription) : result
        } catch {
            return compactDescription(element.debugDescription)
        }
    }

    // MARK: - Snapshot walk

    /// Emits one line per meaningful element. Display depth advances only when a line is emitted,
    /// so dropped layout containers don't leave their children over-indented.
    private static func appendLines(from snapshot: XCUIElementSnapshot, depth: Int, into lines: inout [String]) {
        let childDepth: Int
        if let line = describe(snapshot, depth: depth) {
            lines.append(line)
            childDepth = depth + 1
        } else {
            childDepth = depth
        }
        for child in snapshot.children {
            appendLines(from: child, depth: childDepth, into: &lines)
        }
    }

    /// Returns a single compact line for the element, or `nil` if it carries nothing a model can
    /// act on (a non-interactive node with no identifier, label, value, or placeholder).
    private static func describe(_ s: XCUIElementSnapshot, depth: Int) -> String? {
        let id = s.identifier
        let label = s.label
        let placeholder = s.placeholderValue
        let valueString = s.value as? String

        let hasContent = !id.isEmpty
            || !label.isEmpty
            || (placeholder.map { !$0.isEmpty } ?? false)
            || (valueString.map { !$0.isEmpty } ?? false)
        guard interactiveTypes.contains(s.elementType) || hasContent else { return nil }

        var parts = [typeName(s.elementType)]
        if !id.isEmpty { parts.append("id=\"\(id)\"") }
        if !label.isEmpty { parts.append("label=\"\(label)\"") }
        if let placeholder, !placeholder.isEmpty { parts.append("placeholderValue=\"\(placeholder)\"") }
        if let valueString, !valueString.isEmpty, valueString != label { parts.append("value=\"\(valueString)\"") }
        if !s.isEnabled { parts.append("enabled=false") }
        if s.isSelected { parts.append("selected=true") }

        return String(repeating: "  ", count: depth) + parts.joined(separator: ", ")
    }

    /// Element types worth surfacing even when they carry no identifier or label —
    /// the model may still target them by type or position.
    private static let interactiveTypes: Set<XCUIElement.ElementType> = [
        .button, .textField, .secureTextField, .searchField, .textView,
        .cell, .link, .switch, .toggle, .slider, .stepper, .tab,
        .checkBox, .radioButton, .menuItem, .segmentedControl,
        .picker, .pickerWheel, .datePicker,
    ]

    private static func typeName(_ t: XCUIElement.ElementType) -> String {
        switch t {
        case .button:            return "Button"
        case .textField:         return "TextField"
        case .secureTextField:   return "SecureTextField"
        case .searchField:       return "SearchField"
        case .textView:          return "TextView"
        case .staticText:        return "StaticText"
        case .cell:              return "Cell"
        case .table:             return "Table"
        case .collectionView:    return "CollectionView"
        case .scrollView:        return "ScrollView"
        case .link:              return "Link"
        case .image:             return "Image"
        case .switch:            return "Switch"
        case .toggle:            return "Toggle"
        case .slider:            return "Slider"
        case .stepper:           return "Stepper"
        case .segmentedControl:  return "SegmentedControl"
        case .picker:            return "Picker"
        case .pickerWheel:       return "PickerWheel"
        case .datePicker:        return "DatePicker"
        case .checkBox:          return "CheckBox"
        case .radioButton:       return "RadioButton"
        case .menuItem:          return "MenuItem"
        case .navigationBar:     return "NavigationBar"
        case .toolbar:           return "Toolbar"
        case .tabBar:            return "TabBar"
        case .tab:               return "Tab"
        case .alert:             return "Alert"
        case .sheet:             return "Sheet"
        case .window:            return "Window"
        case .other:             return "Other"
        default:                 return "Element"
        }
    }

    // MARK: - debugDescription fallback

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
