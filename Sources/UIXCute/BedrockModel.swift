/// Bedrock model identifiers supported by UIXCute.
public enum BedrockModel: Sendable {
    /// Claude 3 Haiku — fastest and most cost-effective (default).
    case claudeHaiku
    /// Claude 3.5 Sonnet — best balance of capability and speed; supports vision.
    case claudeSonnet35
    /// Claude 3 Opus — most capable; use for complex multi-step flows.
    case claudeOpus3
    /// Any Bedrock model ID string.
    case custom(String)

    var modelId: String {
        switch self {
        case .claudeHaiku:
            return "anthropic.claude-3-haiku-20240307-v1:0"
        case .claudeSonnet35:
            return "anthropic.claude-3-5-sonnet-20241022-v2:0"
        case .claudeOpus3:
            return "anthropic.claude-3-opus-20240229-v1:0"
        case .custom(let id):
            return id
        }
    }

    /// Whether this model accepts image content blocks.
    var supportsVision: Bool {
        switch self {
        case .claudeHaiku, .claudeSonnet35, .claudeOpus3:
            return true
        case .custom:
            return false
        }
    }
}
