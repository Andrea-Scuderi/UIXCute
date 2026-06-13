import Foundation

/// Inference options forwarded to the Ollama `/api/chat` request.
///
/// The defaults are tuned for agentic UI testing:
/// - `numCtx: 16384` — prevents silent front-truncation of the system prompt and goal
///   that occurs with Ollama's built-in default of 4096 tokens.
/// - `temperature: 0` — deterministic tool choice.
/// - `keepAlive: "10m"` — keeps the model loaded between turns so each step doesn't
///   pay the per-turn model reload latency.
public struct OllamaOptions: Sendable {
    /// Context window size in tokens. Default `16384`.
    public var numCtx: Int
    /// Sampling temperature. Default `0` (deterministic).
    public var temperature: Double
    /// How long Ollama keeps the model loaded after the last request (e.g. `"10m"`, `"1h"`, `"0"` to unload immediately).
    public var keepAlive: String

    public init(numCtx: Int = 16384, temperature: Double = 0, keepAlive: String = "10m") {
        self.numCtx = numCtx
        self.temperature = temperature
        self.keepAlive = keepAlive
    }
}

/// Selects which LLM backend the agent uses.
public enum AgentBackend: Sendable {
    /// AWS Bedrock via Soto (default). Uses `UIXCuteConfiguration.modelId` and `.region`,
    /// falling back to `BEDROCK_MODEL_ID` and `AWS_REGION` environment variables.
    case bedrock

    /// Local Ollama server.
    /// - Parameters:
    ///   - baseURL: Base URL of the Ollama server. Defaults to `http://127.0.0.1:11434`.
    ///   - model: The model tag to use, e.g. `"llama3.2"`.
    ///   - options: Inference options (context size, temperature, keep-alive). Defaults to `OllamaOptions()`.
    case ollama(baseURL: URL = URL(string: "http://127.0.0.1:11434")!, model: String, options: OllamaOptions = OllamaOptions())
}
