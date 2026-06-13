import Testing
import Foundation
@testable import UIXCute

@Test func defaultConfigurationHasExpectedValues() {
    let config = UIXCuteConfiguration.default
    #expect(config.maxSteps == 40)
    #expect(config.perceptionMode == .accessibilityTree)
    #expect(config.region == nil)
}

@Test func configurationIsOverridable() {
    let config = UIXCuteConfiguration(
        region: "eu-west-1",
        maxSteps: 10,
        stepTimeout: 5,
        totalTimeout: 60,
        perceptionMode: .screenshotAndAccessibilityTree
    )
    #expect(config.maxSteps == 10)
    #expect(config.region == "eu-west-1")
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
