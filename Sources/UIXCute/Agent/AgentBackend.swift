import Foundation

/// Selects which LLM backend the agent uses.
public enum AgentBackend: Sendable {
    /// AWS Bedrock via Soto (default). Uses `UIXCuteConfiguration.modelId` and `.region`,
    /// falling back to `BEDROCK_MODEL_ID` and `AWS_REGION` environment variables.
    case bedrock

    /// Local Ollama server.
    /// - Parameters:
    ///   - baseURL: Base URL of the Ollama server. Defaults to `http://localhost:11434`.
    ///   - model: The model tag to use, e.g. `"llama3.2"`.
    case ollama(baseURL: URL = URL(string: "http://127.0.0.1:11434")!, model: String)
}
