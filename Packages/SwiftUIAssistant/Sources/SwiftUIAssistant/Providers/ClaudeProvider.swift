import Foundation
import Synchronization

/// LLM provider that integrates with the Anthropic Claude API
public actor ClaudeProvider: LLMProvider {
    private let apiKey: String
    private let model: String
    private let maxTokens: Int
    private let effort: String
    private let baseURL: URL
    private let idleTimeout: Duration
    private let maxRetries: Int
    private let session: URLSession
    private var pause: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// Initialize the Claude provider
    /// - Parameters:
    ///   - apiKey: Your Anthropic API key
    ///   - model: The Claude model to use (default: claude-opus-5-5)
    ///   - maxTokens: Maximum tokens in the response, thinking included (default: 64000)
    ///   - effort: How much the model thinks: low, medium, high, xhigh or max (default: medium)
    ///   - idleTimeout: How long the response stream may send nothing before the request fails (default: 120 s)
    ///   - maxRetries: How often a request that is overloaded, rate-limited or dropped is retried before any
    ///     of its output was reported (default: 2)
    public init(
        apiKey: String,
        model: String = "claude-opus-5-5",
        maxTokens: Int = 64000,
        effort: String = "medium",
        baseURL: URL = URL(string: "https://api.anthropic.com")!,
        idleTimeout: Duration = .seconds(120),
        maxRetries: Int = 2,
        session: URLSession = .shared
    ) {
        self.apiKey = apiKey
        self.model = model
        self.maxTokens = maxTokens
        self.effort = effort
        self.baseURL = baseURL
        self.idleTimeout = idleTimeout
        self.maxRetries = maxRetries
        self.session = session
    }

    func setPause(_ pause: @escaping @Sendable (Duration) async throws -> Void) {
        self.pause = pause
    }

    public func sendMessage(
        _ message: String,
        systemPrompt: String,
        conversationHistory: [Message],
        tools: [any AssistantTool]
    ) async throws -> LLMResponse {
        try await streamMessage(
            message, systemPrompt: systemPrompt, conversationHistory: conversationHistory, tools: tools
        ) { _ in }
    }

    public func streamMessage(
        _ message: String,
        systemPrompt: String,
        conversationHistory: [Message],
        tools: [any AssistantTool],
        onEvent: @escaping @Sendable (LLMStreamEvent) async -> Void
    ) async throws -> LLMResponse {
        // A timeout ends the call only once `onEvent` returns, so it must return promptly.
        let request = try buildRequest(systemPrompt: systemPrompt, messages: conversationHistory, tools: tools)
        var retries = 0
        while true {
            let reported = Mutex(false)
            do {
                return try await attempt(request) { event in
                    reported.withLock { $0 = true }
                    await onEvent(event)
                }
            } catch {
                // A retry after output was reported would show that output twice.
                guard retries < maxRetries, !reported.withLock({ $0 }),
                    let delay = Self.retryDelay(after: error, retries: retries)
                else { throw (error as? HTTPFailure)?.assistantError ?? error }
                retries += 1
                try await pause(delay)
            }
        }
    }

    /// How long to wait before retrying `error`, or nil when a retry would fail the same way
    static func retryDelay(after error: any Error, retries: Int) -> Duration? {
        let backoff = Duration.seconds(1 << retries)
        switch error {
        case let failure as HTTPFailure:
            guard [408, 409, 429].contains(failure.status) || failure.status >= 500 else { return nil }
            return failure.retryAfter.map { .seconds(min($0, 60)) } ?? backoff
        case let error as URLError:
            let transient: [URLError.Code] = [
                .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
            ]
            return transient.contains(error.code) ? backoff : nil
        default:
            return nil
        }
    }

    private func attempt(
        _ request: URLRequest, onEvent: @escaping @Sendable (LLMStreamEvent) async -> Void
    ) async throws -> LLMResponse {
        let session = session
        let idleTimeout = idleTimeout
        let activity = ActivityClock()

        return try await withThrowingTaskGroup(of: LLMResponse?.self) { group in
            group.addTask {
                try await Self.receive(request, session: session, activity: activity, onEvent: onEvent)
            }
            group.addTask {
                try await activity.expire(after: idleTimeout)
                return nil
            }
            defer { group.cancelAll() }
            guard let response = try await group.next() ?? nil else { throw URLError(.timedOut) }
            return response
        }
    }

    private static func receive(
        _ request: URLRequest,
        session: URLSession,
        activity: ActivityClock,
        onEvent: @Sendable (LLMStreamEvent) async -> Void
    ) async throws -> LLMResponse {
        let (bytes, response) = try await session.bytes(for: request)
        activity.touch()

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AssistantError.networkError("Invalid response type")
        }

        guard httpResponse.statusCode == 200 else {
            var body = Data()
            for try await byte in bytes {
                activity.touch()
                body.append(byte)
            }
            throw HTTPFailure(
                status: httpResponse.statusCode,
                body: String(data: body, encoding: .utf8) ?? "Unknown error",
                retryAfter: httpResponse.value(forHTTPHeaderField: "Retry-After").flatMap { Double($0) }
            )
        }

        var accumulator = ClaudeStreamAccumulator()
        var line = Data()

        func process(_ line: Data) async throws {
            try Task.checkCancellation()
            activity.touch()
            guard let payload = try ClaudeStreamAccumulator.payload(ofLine: line) else { return }
            for event in try accumulator.apply(payload) {
                await onEvent(event)
                activity.touch()
            }
        }

        for try await byte in bytes {
            if byte == UInt8(ascii: "\n") {
                try await process(line)
                line.removeAll(keepingCapacity: true)
            } else {
                line.append(byte)
            }
        }
        try await process(line)

        guard let finished = accumulator.response else {
            throw AssistantError.networkError("The response stream ended before the message was complete")
        }
        return finished
    }

    /// An error status, from the HTTP response or a stream `error` event; the caller sees `assistantError`
    struct HTTPFailure: Error {
        let status: Int
        let body: String
        let retryAfter: TimeInterval?

        var assistantError: AssistantError { ClaudeProvider.httpError(status: status, body: body, retryAfter: retryAfter) }
    }

    static func httpError(status: Int, body: String, retryAfter: TimeInterval?) -> AssistantError {
        switch status {
        case 401: .authenticationFailed("Invalid API key")
        case 429: .rateLimited(retryAfter: retryAfter)
        default: .providerError("HTTP \(status): \(body)")
        }
    }

    // MARK: - Request Building

    func buildRequest(
        systemPrompt: String,
        messages: [Message],
        tools: [any AssistantTool]
    ) throws -> URLRequest {
        let url = baseURL.appendingPathComponent("/v1/messages")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        // URLSession applies this between packets, not to the whole response.
        request.timeoutInterval = idleTimeout.seconds
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01,compact-2026-01-12", forHTTPHeaderField: "anthropic-beta")

        var body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": systemPrompt,
            "thinking": ["type": "adaptive", "display": "summarized"],
            "output_config": ["effort": effort],
            "messages": formatMessages(messages),
            // One breakpoint the API moves to the end of each request, so every turn reads the last one's prefix.
            "cache_control": ["type": "ephemeral"],
            // A request a safety classifier declines is retried on a model the API picks for its category.
            "fallbacks": "default",
            // Past 150K input tokens the API summarizes the earlier conversation into a compaction block.
            "context_management": ["edits": [["type": "compact_20260112", "instructions": Self.compactionInstructions]]],
            "stream": true,
        ]

        if !tools.isEmpty {
            body["tools"] = tools.map { formatTool($0) }
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// The compaction summary prompt; its last sentence keeps the model from calling a tool instead of summarizing.
    static let compactionInstructions = """
        Summarize the transcript inside <summary></summary> tags. Include relevant information in the summary such that this conversation will be continued by a new context window without needing to redo work or be reprovided with relevant constraints or context. Be sure to preserve: (1) any difficulties or problems that came up, and how they were handled or resolved; (2) any possibilities, options, or approaches that were raised, tried, or set aside, and why; (3) anything that was asked for, decided, agreed, ruled out, or established as a preference, constraint, or boundary - stated exactly; (4) exactly where things stand now - what has been covered, settled, or completed so far; (5) anything still open, unresolved, promised, or expected to happen next; (6) specific details that would be hard to reconstruct - names, numbers, dates, exact wording, links or references - kept exactly. Be complete on these even at the cost of length; keep everything else concise. Weight the two voices differently: keep what the user said, asked for, shared, or established carefully and close to their own words; your own explanations and reasoning can be condensed much further, to what they concluded or produced - as long as nothing in the six items above is dropped. Do not call any tools while writing this summary; respond with text only.
        """

    /// The API expects every tool result of a round in one user message.
    private func formatMessages(_ messages: [Message]) -> [[String: Any]] {
        var formatted: [[String: Any]] = []
        var previousWasToolResult = false
        for message in messages {
            guard let entry = formatMessage(message) else { continue }
            let isToolResult = message.role == .toolResult
            if isToolResult, previousWasToolResult,
                let blocks = entry["content"] as? [[String: Any]],
                let earlier = formatted.last?["content"] as? [[String: Any]]
            {
                formatted[formatted.count - 1]["content"] = earlier + blocks
            } else {
                formatted.append(entry)
            }
            previousWasToolResult = isToolResult
        }
        return formatted
    }

    private func formatMessage(_ message: Message) -> [String: Any]? {
        switch message.role {
        case .system:
            // System messages are handled separately
            return nil

        case .user:
            guard let context = message.context else {
                return ["role": "user", "content": message.content]
            }
            return [
                "role": "user",
                "content": [
                    ["type": "text", "text": "<context>\n\(context)\n</context>"],
                    ["type": "text", "text": message.content],
                ],
            ]

        case .assistant:
            if let rawContent = message.rawContent {
                return [
                    "role": "assistant",
                    "content": rawContent.map(\.anyValue),
                ]
            }

            var content: [[String: Any]] = []

            if !message.content.isEmpty {
                content.append([
                    "type": "text",
                    "text": message.content,
                ])
            }

            if let toolCalls = message.toolCalls {
                for call in toolCalls {
                    content.append([
                        "type": "tool_use",
                        "id": call.id,
                        "name": call.name,
                        "input": call.arguments.toAnyDict,
                    ])
                }
            }

            return [
                "role": "assistant",
                "content": content.isEmpty ? message.content : content,
            ]

        case .toolResult:
            guard let toolCallId = message.toolCallId else { return nil }

            return [
                "role": "user",
                "content": [
                    [
                        "type": "tool_result",
                        "tool_use_id": toolCallId,
                        "content": toolResultContent(message),
                    ]
                ],
            ]
        }
    }

    /// The text alone as a string, or with images as text and image blocks
    private func toolResultContent(_ message: Message) -> Any {
        guard !message.images.isEmpty else { return message.content }
        // The API refuses empty text blocks.
        var blocks: [[String: Any]] = message.content.isEmpty ? [] : [["type": "text", "text": message.content]]
        for image in message.images {
            if let caption = image.caption, !caption.isEmpty {
                blocks.append(["type": "text", "text": caption])
            }
            blocks.append([
                "type": "image",
                "source": [
                    "type": "base64",
                    "media_type": image.mediaType,
                    "data": image.data.base64EncodedString(),
                ],
            ])
        }
        return blocks
    }

    private func formatTool(_ tool: any AssistantTool) -> [String: Any] {
        var properties: [String: Any] = [:]
        var required: [String] = []

        for param in tool.parameters {
            properties[param.name] = param.toJSONSchema().toAnyDict
            if param.required {
                required.append(param.name)
            }
        }

        return [
            "name": tool.name,
            "description": tool.description,
            // Each call's input streams as the model writes it instead of arriving in one piece.
            "eager_input_streaming": true,
            "input_schema": [
                "type": "object",
                "properties": properties,
                "required": required,
            ],
        ]
    }

    // MARK: - Response Parsing

    func parseResponse(_ data: Data) throws -> LLMResponse {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AssistantError.parsingError("Invalid JSON response")
        }
        return try Self.parseMessage(json)
    }

    static func parseMessage(_ json: [String: Any]) throws -> LLMResponse {

        // Parse stop reason
        let stopReasonString = json["stop_reason"] as? String ?? "end_turn"
        let stopReason: LLMResponse.StopReason

        switch stopReasonString {
        case "end_turn":
            stopReason = .endTurn
        case "tool_use":
            stopReason = .toolUse
        case "max_tokens":
            stopReason = .maxTokens
        case "stop_sequence":
            stopReason = .stopSequence
        case "refusal":
            stopReason = .refusal
        default:
            stopReason = .endTurn
        }

        // Parse content
        guard let fullContent = json["content"] as? [[String: Any]] else {
            throw AssistantError.parsingError("Missing content in response")
        }
        // Before the last fallback block only the declined attempts' text continues; their other blocks
        // must not run or be sent back.
        let boundary = fullContent.lastIndex { $0["type"] as? String == "fallback" } ?? 0
        let contentArray = fullContent.enumerated().compactMap { index, block -> [String: Any]? in
            guard index < boundary else { return block }
            return ["text", "fallback"].contains(block["type"] as? String) ? block : nil
        }

        var textContent: String?
        var toolCalls: [ToolCall] = []

        for block in contentArray {
            guard let type = block["type"] as? String else { continue }

            switch type {
            case "text":
                if let text = block["text"] as? String {
                    textContent = (textContent ?? "") + text
                }

            case "tool_use":
                guard let id = block["id"] as? String,
                    let name = block["name"] as? String,
                    let input = block["input"] as? [String: Any],
                    let arguments = [String: JSONValue](fromAny: input)
                else {
                    continue
                }

                let toolCall = ToolCall(
                    id: id,
                    name: name,
                    arguments: arguments,
                    status: .pending
                )
                toolCalls.append(toolCall)

            default:
                break
            }
        }

        // Parse usage
        var usage: LLMResponse.Usage?
        if let usageDict = json["usage"] as? [String: Any],
            let inputTokens = usageDict["input_tokens"] as? Int,
            let outputTokens = usageDict["output_tokens"] as? Int
        {
            // With compaction the top-level counts leave out the summarizing step; the iterations hold all of it.
            let iterations = usageDict["iterations"] as? [[String: Any]] ?? []
            func total(_ key: String, else topLevel: Int) -> Int {
                iterations.isEmpty ? topLevel : iterations.reduce(0) { $0 + ($1[key] as? Int ?? 0) }
            }
            usage = LLMResponse.Usage(
                inputTokens: total("input_tokens", else: inputTokens),
                outputTokens: total("output_tokens", else: outputTokens),
                cacheReadInputTokens: usageDict["cache_read_input_tokens"] as? Int ?? 0,
                cacheCreationInputTokens: usageDict["cache_creation_input_tokens"] as? Int ?? 0
            )
        }

        return LLMResponse(
            content: textContent,
            toolCalls: toolCalls.isEmpty ? nil : toolCalls,
            stopReason: stopReason,
            usage: usage,
            rawContent: contentArray.compactMap { JSONValue($0) },
            refusalCategory: (json["stop_details"] as? [String: Any])?["category"] as? String
        )
    }
}
