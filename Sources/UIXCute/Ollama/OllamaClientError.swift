enum OllamaClientError: Error, CustomStringConvertible {
    case httpError(statusCode: Int, body: String)
    case toolsNotSupported(model: String)
    case emptyResponse

    var description: String {
        switch self {
        case .httpError(let code, let body):
            return "HTTP \(code): \(body)"
        case .toolsNotSupported(let model):
            return """
                '\(model)' does not support tool calling. \
                UIXCute requires a model with tool-call support. \
                Supported Ollama models include: llama3.2, llama3.1, qwen3:8b, qwen2.5, mistral-nemo.
                """
        case .emptyResponse:
            return "empty response"
        }
    }
}
