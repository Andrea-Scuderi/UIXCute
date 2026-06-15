import Testing
import Foundation
import Darwin
@testable import UIXCute

@Test func defaultBedrockConfig_resolvesDefaults() {
    let savedModelId = ProcessInfo.processInfo.environment["BEDROCK_MODEL_ID"]
    let savedRegion = ProcessInfo.processInfo.environment["AWS_REGION"]
    unsetenv("BEDROCK_MODEL_ID")
    unsetenv("AWS_REGION")
    defer {
        if let v = savedModelId { setenv("BEDROCK_MODEL_ID", v, 1) } else { unsetenv("BEDROCK_MODEL_ID") }
        if let v = savedRegion  { setenv("AWS_REGION",       v, 1) } else { unsetenv("AWS_REGION") }
    }
    let config = BedrockConfig()
    #expect(config.modelId == "us.anthropic.claude-haiku-4-5-20251001-v1:0")
    #expect(config.region == "us-east-1")
    #expect(config.endpoint == nil)
}

@Test func bedrockConfig_roundtrip() {
    let config = BedrockConfig(
        modelId: "us.anthropic.claude-sonnet-4-6",
        region: "eu-west-1",
        endpoint: "https://bedrock.example.com"
    )
    #expect(config.modelId == "us.anthropic.claude-sonnet-4-6")
    #expect(config.region == "eu-west-1")
    #expect(config.endpoint == "https://bedrock.example.com")
}

@Test func agentBackend_bedrockDefaultConfig() {
    let savedModelId = ProcessInfo.processInfo.environment["BEDROCK_MODEL_ID"]
    let savedRegion = ProcessInfo.processInfo.environment["AWS_REGION"]
    unsetenv("BEDROCK_MODEL_ID")
    unsetenv("AWS_REGION")
    defer {
        if let v = savedModelId { setenv("BEDROCK_MODEL_ID", v, 1) } else { unsetenv("BEDROCK_MODEL_ID") }
        if let v = savedRegion  { setenv("AWS_REGION",       v, 1) } else { unsetenv("AWS_REGION") }
    }
    let backend = AgentBackend.bedrock()
    guard case .bedrock(let config) = backend else {
        Issue.record("Expected .bedrock case")
        return
    }
    #expect(config.modelId == "us.anthropic.claude-haiku-4-5-20251001-v1:0")
    #expect(config.region == "us-east-1")
    #expect(config.endpoint == nil)
}

@Test func agentBackend_bedrockWithExplicitOptions() {
    let backend = AgentBackend.bedrock(config: BedrockConfig(region: "ap-southeast-1"))
    guard case .bedrock(let config) = backend else {
        Issue.record("Expected .bedrock case")
        return
    }
    #expect(config.region == "ap-southeast-1")
}
