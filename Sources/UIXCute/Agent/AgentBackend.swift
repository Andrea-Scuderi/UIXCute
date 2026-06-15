import Foundation

/// Connection and model options for the AWS Bedrock backend.
public struct BedrockConfig: Sendable {
    /// Bedrock model ID. Resolved at init time from the explicit value, then the `BEDROCK_MODEL_ID`
    /// env var, then `"us.anthropic.claude-haiku-4-5-20251001-v1:0"`.
    public let modelId: String
    /// AWS region. Resolved at init time from the explicit value, then the `AWS_REGION` env var,
    /// then `"us-east-1"`.
    public let region: String
    /// Optional endpoint override (e.g. for a proxy or VPC endpoint).
    public let endpoint: String?

    public init(modelId: String? = nil, region: String? = nil, endpoint: String? = nil) {
        self.modelId = modelId
            ?? ProcessInfo.processInfo.environment["BEDROCK_MODEL_ID"]
            ?? "us.anthropic.claude-haiku-4-5-20251001-v1:0"
        self.region = region
            ?? ProcessInfo.processInfo.environment["AWS_REGION"]
            ?? "us-east-1"
        self.endpoint = endpoint
    }
}

/// Connection, model, and inference options for the Ollama backend.
///
/// The inference defaults are tuned for agentic UI testing:
/// - `numCtx: 16384` — prevents silent front-truncation of the system prompt and goal
///   that occurs with Ollama's built-in default of 4096 tokens.
/// - `temperature: 0` — deterministic tool choice.
/// - `keepAlive: "10m"` — keeps the model loaded between turns so each step doesn't
///   pay the per-turn model reload latency.
public struct OllamaConfig: Sendable {
    /// The model tag to use, e.g. `"llama3.2"` or `"qwen3:8b"`.
    public let model: String
    /// Base URL of the Ollama server. Default `http://127.0.0.1:11434` (explicit IPv4
    /// avoids macOS IPv6-first resolution when Ollama only binds to IPv4).
    public let baseURL: URL
    /// Context window size in tokens. Default `16384`.
    public let numCtx: Int
    /// Sampling temperature. Default `0` (deterministic).
    public let temperature: Double
    /// How long Ollama keeps the model loaded after the last request (e.g. `"10m"`, `"1h"`, `"0"` to unload immediately).
    public let keepAlive: String

    public init(
        model: String,
        baseURL: URL = URL(string: "http://127.0.0.1:11434")!,
        numCtx: Int = 16384,
        temperature: Double = 0,
        keepAlive: String = "10m"
    ) {
        self.model = model
        self.baseURL = baseURL
        self.numCtx = numCtx
        self.temperature = temperature
        self.keepAlive = keepAlive
    }
}

/// Selects which LLM backend the agent uses.
public enum AgentBackend: Sendable {
    /// AWS Bedrock via the Soto Converse API.
    /// - Parameter config: Connection and model overrides. All fields default to `nil`, deferring
    ///   to `BEDROCK_MODEL_ID` / `AWS_REGION` environment variables and then built-in defaults.
    case bedrock(config: BedrockConfig = BedrockConfig())

    /// Local Ollama server.
    /// - Parameter config: Connection, model, and inference settings. `model` is required;
    ///   all other fields have defaults (`baseURL` → `http://127.0.0.1:11434`, `numCtx` → 16384,
    ///   `temperature` → 0, `keepAlive` → `"10m"`).
    case ollama(config: OllamaConfig)
}
