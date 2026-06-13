import Foundation

/// Decorator that wraps any `LLMClientProtocol` and appends one JSONL line per
/// `converse()` call to a file on disk.
///
/// Declared as an `actor` to serialise `FileHandle` writes without a lock.
/// Image blocks in messages are replaced with a byte-count placeholder so log
/// files stay manageable.
public actor LoggingLLMClient: LLMClientProtocol {

    private let inner: any LLMClientProtocol
    private let fileHandle: FileHandle

    /// Creates a logging wrapper. Opens (and creates if necessary) the file at `logFileURL`.
    /// Throws a `CocoaError` if the path is not writable.
    public init(wrapping inner: any LLMClientProtocol, logFileURL: URL) throws {
        self.inner = inner
        let fm = FileManager.default
        let dir = logFileURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if !fm.fileExists(atPath: logFileURL.path) {
            fm.createFile(atPath: logFileURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: logFileURL)
        try handle.seekToEnd()
        self.fileHandle = handle
    }

    deinit {
        try? fileHandle.close()
    }

    public func converse(
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition]
    ) async throws -> AgentTurnResult {
        let start = Date()
        do {
            let result = try await inner.converse(system: system, messages: messages, tools: tools)
            let durationMs = Int(Date().timeIntervalSince(start) * 1000)
            appendRecord(timestamp: start, durationMs: durationMs,
                         system: system, messages: messages, tools: tools, result: result)
            return result
        } catch {
            let durationMs = Int(Date().timeIntervalSince(start) * 1000)
            appendErrorRecord(timestamp: start, durationMs: durationMs,
                              system: system, messages: messages, tools: tools, error: error)
            throw error
        }
    }

    // MARK: - Private helpers

    private func appendRecord(
        timestamp: Date,
        durationMs: Int,
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition],
        result: AgentTurnResult
    ) {
        var responseDict: [String: Any] = [
            "stopReason": stopReasonString(result.stopReason),
            "content": result.content.map(messageContentToDict),
            "toolCalls": result.toolCalls.map { tc -> [String: Any] in
                ["id": tc.id, "name": tc.name, "input": tc.input]
            }
        ]
        if let usage = result.tokenUsage {
            responseDict["tokenUsage"] = ["inputTokens": usage.inputTokens, "outputTokens": usage.outputTokens]
        }
        let record: [String: Any] = [
            "timestamp": iso8601(timestamp),
            "durationMs": durationMs,
            "system": system,
            "messages": messages.map(conversationMessageToDict),
            "tools": tools.map(toolDefinitionToDict),
            "response": responseDict
        ]
        writeRecord(record)
    }

    private func appendErrorRecord(
        timestamp: Date,
        durationMs: Int,
        system: String,
        messages: [ConversationMessage],
        tools: [ToolDefinition],
        error: any Error
    ) {
        let record: [String: Any] = [
            "timestamp": iso8601(timestamp),
            "durationMs": durationMs,
            "system": system,
            "messages": messages.map(conversationMessageToDict),
            "tools": tools.map(toolDefinitionToDict),
            "error": error.localizedDescription
        ]
        writeRecord(record)
    }

    private func writeRecord(_ record: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(record),
              let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys , .withoutEscapingSlashes]),
              let newline = "\n".data(using: .utf8) else { return }
        try? fileHandle.write(contentsOf: data + newline)
    }
}

// MARK: - Serialisation helpers (module-private free functions)

private func messageContentToDict(_ content: MessageContent) -> [String: Any] {
    switch content {
    case .text(let t):
        return ["type": "text", "text": t]
    case .image(let b64):
        let approxBytes = b64.utf8.count * 3 / 4
        return ["type": "image", "data": "<image: base64, \(approxBytes) bytes>"]
    case .toolResult(let id, let nested, let isError):
        return [
            "type": "toolResult",
            "id": id,
            "isError": isError,
            "content": nested.map(messageContentToDict)
        ]
    case .toolUse(let id, let name, let input):
        return ["type": "toolUse", "id": id, "name": name, "input": input]
    }
}

private func conversationMessageToDict(_ msg: ConversationMessage) -> [String: Any] {
    ["role": msg.role == .user ? "user" : "assistant",
     "content": msg.content.map(messageContentToDict)]
}

private func toolDefinitionToDict(_ tool: ToolDefinition) -> [String: Any] {
    ["name": tool.name, "description": tool.description, "inputSchema": tool.inputSchema]
}

private func stopReasonString(_ reason: AgentStopReason) -> String {
    switch reason {
    case .endTurn:   return "end_turn"
    case .toolUse:   return "tool_use"
    case .maxTokens: return "max_tokens"
    case .other:     return "other"
    }
}

private func iso8601(_ date: Date) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: date)
}
