import Testing
import Foundation
@testable import UIXCute

@Test func defaultConfigurationHasExpectedValues() {
    let config = UIXCuteConfiguration.default
    #expect(config.maxSteps == 40)
    #expect(config.perceptionMode == .accessibilityTree)
}

@Test func configurationIsOverridable() {
    let config = UIXCuteConfiguration(
        maxSteps: 10,
        stepTimeout: 5,
        totalTimeout: 60,
        perceptionMode: .screenshotAndAccessibilityTree
    )
    #expect(config.maxSteps == 10)
    #expect(config.perceptionMode == .screenshotAndAccessibilityTree)
}

@Test func screenshotFallback_configurationRoundtrip() {
    let config = UIXCuteConfiguration(perceptionMode: .screenshotFallback)
    #expect(config.perceptionMode == .screenshotFallback)
}

@Test func logFileURL_roundtrip() {
    let url = URL(fileURLWithPath: "/tmp/test.jsonl")
    let config = UIXCuteConfiguration(logFileURL: url)
    #expect(config.logFileURL == url)
}

@Test func defaultConfiguration_logFileURLIsNil() {
    #expect(UIXCuteConfiguration.default.logFileURL == nil)
}

@Test func maxAccessibilityTreeLines_roundtrip() {
    let config = UIXCuteConfiguration(maxAccessibilityTreeLines: 300)
    #expect(config.maxAccessibilityTreeLines == 300)
}

@Test func maxAccessibilityTreeLines_defaultIsNil() {
    #expect(UIXCuteConfiguration.default.maxAccessibilityTreeLines == nil)
}

@Test func maxHistoryMessagePairs_roundtrip() {
    let config = UIXCuteConfiguration(maxHistoryMessagePairs: 10)
    #expect(config.maxHistoryMessagePairs == 10)
}

@Test func maxHistoryMessagePairs_defaultIsNil() {
    #expect(UIXCuteConfiguration.default.maxHistoryMessagePairs == nil)
}
