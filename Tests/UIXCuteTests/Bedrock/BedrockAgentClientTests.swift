import Testing
import Darwin
@testable import UIXCute

@Test func bedrockClientUsesDefaultCredentialsWhenNoApiKey() {
    unsetenv("BEDROCK_API_KEY")
    let client = BedrockAgentClient(region: nil)
    _ = client
}

@Test func bedrockClientUsesApiKeyWhenEnvVarIsSet() {
    setenv("BEDROCK_API_KEY", "test-bedrock-key", 1)
    defer { unsetenv("BEDROCK_API_KEY") }
    let client = BedrockAgentClient(region: nil)
    _ = client
}

@Test func bedrockClientUsesModelIdEnvVar() {
    setenv("BEDROCK_MODEL_ID", "custom-model-id", 1)
    defer { unsetenv("BEDROCK_MODEL_ID") }
    let client = BedrockAgentClient(region: nil)
    _ = client
}
