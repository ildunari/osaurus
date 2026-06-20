import Foundation

// MARK: - Hermes API Server /v1/runs support

struct HermesRunStartResponse: Decodable, Sendable, Equatable {
    let run_id: String
    let status: String
}

struct HermesRunEvent: Decodable, Sendable, Equatable {
    let event: String
    let run_id: String?
    let timestamp: Double?
    let delta: String?
    let output: String?
    let error: JSONValue?
    let tool: String?
    let preview: String?
    let text: String?
    let duration: Double?
    let choices: [String]?
    let choice: String?
    let resolved: Int?
    let usage: [String: Int]?
}

struct HermesRunApprovalResponse: Decodable, Sendable, Equatable {
    let object: String?
    let run_id: String
    let choice: String
    let resolved: Int
}

struct HermesRunStopResponse: Decodable, Sendable, Equatable {
    let run_id: String
    let status: String
}

struct HermesCapabilitiesResponse: Decodable, Sendable, Equatable {
    struct Auth: Decodable, Sendable, Equatable {
        let type: String?
        let required: Bool?
    }

    struct Runtime: Decodable, Sendable, Equatable {
        let mode: String?
        let tool_execution: String?
        let split_runtime: Bool?
        let description: String?
    }

    struct Endpoint: Decodable, Sendable, Equatable {
        let method: String?
        let path: String?
    }

    let object: String?
    let platform: String?
    let model: String?
    let auth: Auth?
    let runtime: Runtime?
    let features: [String: JSONValue]?
    let endpoints: [String: Endpoint]?
}

struct HermesSkillSummary: Decodable, Sendable, Equatable {
    let name: String?
    let description: String?
    let category: String?
}

struct HermesSkillsResponse: Decodable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey { case object, data }

    let object: String?
    let data: [HermesSkillSummary]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        object = try container.decodeIfPresent(String.self, forKey: .object)
        data = try container.decodeIfPresent([HermesSkillSummary].self, forKey: .data) ?? []
    }
}

struct HermesToolsetSummary: Decodable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey { case name, label, description, enabled, configured, tools }

    let name: String?
    let label: String?
    let description: String?
    let enabled: Bool
    let configured: Bool
    let tools: [String]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        label = try container.decodeIfPresent(String.self, forKey: .label)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        configured = try container.decodeIfPresent(Bool.self, forKey: .configured) ?? false
        tools = try container.decodeIfPresent([String].self, forKey: .tools) ?? []
    }
}

struct HermesToolsetsResponse: Decodable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey { case object, platform, data }

    let object: String?
    let platform: String?
    let data: [HermesToolsetSummary]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        object = try container.decodeIfPresent(String.self, forKey: .object)
        platform = try container.decodeIfPresent(String.self, forKey: .platform)
        data = try container.decodeIfPresent([HermesToolsetSummary].self, forKey: .data) ?? []
    }
}

struct HermesRunSSEParser: Sendable {
    private var dataLines: [String] = []

    mutating func appendLine(_ rawLine: String) throws -> [HermesRunEvent] {
        let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
        if line.trimmingCharacters(in: .whitespaces).isEmpty {
            return try flushEvent()
        }
        if line.hasPrefix(":") {
            return []
        }
        if line.hasPrefix("data:") {
            var value = String(line.dropFirst(5))
            if value.hasPrefix(" ") {
                value.removeFirst()
            }
            dataLines.append(value)
        }
        return []
    }

    mutating func append(_ data: Data) throws -> [HermesRunEvent] {
        let text = String(decoding: data, as: UTF8.self)
        var events: [HermesRunEvent] = []
        for line in text.components(separatedBy: .newlines) {
            events.append(contentsOf: try appendLine(line))
        }
        return events
    }

    mutating func finish() throws -> [HermesRunEvent] {
        try flushEvent()
    }

    private mutating func flushEvent() throws -> [HermesRunEvent] {
        guard !dataLines.isEmpty else { return [] }
        let payload = dataLines.joined(separator: "\n")
        dataLines.removeAll(keepingCapacity: true)
        let event = try JSONDecoder().decode(HermesRunEvent.self, from: Data(payload.utf8))
        return [event]
    }
}

struct HermesRunAPIClient: Sendable {
    let provider: RemoteProvider
    let headers: [String: String]
    let session: URLSession

    init(provider: RemoteProvider, headers: [String: String], session: URLSession = GlobalProxySettings.sharedSession()) {
        self.provider = provider
        self.headers = headers
        self.session = session
    }

    private struct RunSubmitRequest: Encodable {
        let input: [RunMessage]
        let model: String?
        let instructions: String?
        let session_id: String?
    }

    private struct RunMessage: Encodable {
        let role: String
        let content: String
    }

    private struct ApprovalRequest: Encodable {
        let choice: String
        let resolve_all: Bool?
    }

    private struct EmptyBody: Encodable {}

    func fetchCapabilities() async throws -> HermesCapabilitiesResponse {
        try await getJSON(path: "/capabilities", operation: "capabilities")
    }

    func fetchSkills() async throws -> HermesSkillsResponse {
        try await getJSON(path: "/skills", operation: "skills")
    }

    func fetchToolsets() async throws -> HermesToolsetsResponse {
        try await getJSON(path: "/toolsets", operation: "toolsets")
    }

    func startRun(
        messages: [ChatMessage],
        parameters: GenerationParameters,
        requestedModel: String?,
        instructions: String? = nil
    ) async throws -> HermesRunStartResponse {
        guard provider.providerType == .hermes else {
            throw RemoteProviderServiceError.requestFailed("Hermes runs require a Hermes provider")
        }
        guard let url = provider.url(for: "/runs") else {
            throw RemoteProviderServiceError.invalidURL
        }

        let payload = RunSubmitRequest(
            input: messages.map { RunMessage(role: $0.role, content: $0.content ?? "") },
            model: extractModelName(requestedModel),
            instructions: instructions,
            session_id: parameters.sessionId
        )
        var request = try jsonRequest(url: url, method: "POST", body: payload)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data, operation: "start")
        return try JSONDecoder().decode(HermesRunStartResponse.self, from: data)
    }

    func streamEvents(runId: String) async throws -> AsyncThrowingStream<HermesRunEvent, Error> {
        guard provider.providerType == .hermes else {
            throw RemoteProviderServiceError.requestFailed("Hermes run events require a Hermes provider")
        }
        guard let url = provider.url(for: "/runs/\(runId)/events") else {
            throw RemoteProviderServiceError.invalidURL
        }

        var request = baseRequest(url: url, method: "GET")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let currentSession = session

        let (stream, continuation) = AsyncThrowingStream<HermesRunEvent, Error>.makeStream()
        let task = Task {
            do {
                let (bytes, response) = try await currentSession.bytes(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw RemoteProviderServiceError.invalidResponse
                }
                guard (200..<300).contains(httpResponse.statusCode) else {
                    throw RemoteProviderServiceError.requestFailed("Hermes run event stream failed with HTTP \(httpResponse.statusCode)")
                }

                var parser = HermesRunSSEParser()
                var lineData = Data()
                for try await byte in bytes {
                    if byte == 10 { // \n
                        let line = String(decoding: lineData, as: UTF8.self)
                        for event in try parser.appendLine(line) {
                            continuation.yield(event)
                        }
                        lineData.removeAll(keepingCapacity: true)
                    } else if byte != 13 { // \r
                        lineData.append(byte)
                    }
                }
                if !lineData.isEmpty {
                    let line = String(decoding: lineData, as: UTF8.self)
                    for event in try parser.appendLine(line) {
                        continuation.yield(event)
                    }
                }
                for event in try parser.finish() {
                    continuation.yield(event)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    func stopRun(runId: String) async throws -> HermesRunStopResponse {
        guard provider.providerType == .hermes else {
            throw RemoteProviderServiceError.requestFailed("Hermes run stop requires a Hermes provider")
        }
        guard let url = provider.url(for: "/runs/\(runId)/stop") else {
            throw RemoteProviderServiceError.invalidURL
        }
        let request = try jsonRequest(url: url, method: "POST", body: EmptyBody())
        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data, operation: "stop")
        return try JSONDecoder().decode(HermesRunStopResponse.self, from: data)
    }

    func approveRun(runId: String, choice: String, resolveAll: Bool? = nil) async throws -> HermesRunApprovalResponse {
        guard provider.providerType == .hermes else {
            throw RemoteProviderServiceError.requestFailed("Hermes run approval requires a Hermes provider")
        }
        guard let url = provider.url(for: "/runs/\(runId)/approval") else {
            throw RemoteProviderServiceError.invalidURL
        }
        let body = ApprovalRequest(choice: choice, resolve_all: resolveAll)
        let request = try jsonRequest(url: url, method: "POST", body: body)
        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data, operation: "approval")
        return try JSONDecoder().decode(HermesRunApprovalResponse.self, from: data)
    }

    func streamRunText(
        messages: [ChatMessage],
        parameters: GenerationParameters,
        requestedModel: String?,
        instructions: String? = nil
    ) async throws -> AsyncThrowingStream<String, Error> {
        let run = try await startRun(
            messages: messages,
            parameters: parameters,
            requestedModel: requestedModel,
            instructions: instructions
        )
        let events = try await streamEvents(runId: run.run_id)
        return AsyncThrowingStream<String, Error> { continuation in
            let task = Task {
                var sawDelta = false
                do {
                    var toolCompletionSequence = 0
                    for try await event in events {
                        switch event.event {
                        case "message.delta":
                            if let delta = event.delta, !delta.isEmpty {
                                sawDelta = true
                                continuation.yield(delta)
                            }
                        case "reasoning.available":
                            if let text = event.text, !text.isEmpty {
                                continuation.yield(StreamingReasoningHint.encode(text))
                            }
                        case "tool.started":
                            if let tool = event.tool, !tool.isEmpty {
                                continuation.yield(StreamingToolHint.encode(tool))
                            }
                        case "tool.completed":
                            if let tool = event.tool, !tool.isEmpty {
                                toolCompletionSequence += 1
                                let status = event.error?.isTruthy == true ? "Error" : "Completed"
                                continuation.yield(StreamingToolHint.encodeDone(
                                    callId: "\(event.run_id ?? "hermes")-\(tool)-\(toolCompletionSequence)",
                                    name: tool,
                                    arguments: "",
                                    result: status
                                ))
                            }
                        case "run.completed":
                            if !sawDelta, let output = event.output, !output.isEmpty {
                                continuation.yield(output)
                            }
                            continuation.finish()
                        case "run.failed":
                            throw RemoteProviderServiceError.streamingError(event.error?.userFacingString ?? "Hermes run failed")
                        case "run.cancelled":
                            throw CancellationError()
                        default:
                            continue
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func getJSON<T: Decodable>(path: String, operation: String) async throws -> T {
        guard provider.providerType == .hermes else {
            throw RemoteProviderServiceError.requestFailed("Hermes \(operation) requires a Hermes provider")
        }
        guard let url = provider.url(for: path) else {
            throw RemoteProviderServiceError.invalidURL
        }
        var request = baseRequest(url: url, method: "GET")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data, operation: operation)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func baseRequest(url: URL, method: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = provider.disableTimeout ? RemoteProvider.unboundedTimeout : max(provider.timeout, 120)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return request
    }

    private func jsonRequest<T: Encodable>(url: URL, method: String, body: T) throws -> URLRequest {
        var request = baseRequest(url: url, method: method)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder.osaurusCanonical(prettyPrinted: true).encode(body)
        return request
    }

    private func extractModelName(_ requestedModel: String?) -> String? {
        guard let model = requestedModel?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty else {
            return nil
        }
        let prefix = provider.name
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        if model.lowercased().hasPrefix(prefix + "/") {
            let startIndex = model.index(model.startIndex, offsetBy: prefix.count + 1)
            return String(model[startIndex...])
        }
        return model
    }

    private func validate(response: URLResponse, data: Data, operation: String) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw RemoteProviderServiceError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw RemoteProviderServiceError.requestFailed(
                "Hermes run \(operation) failed: \(Self.extractErrorMessage(from: data, statusCode: httpResponse.statusCode))"
            )
        }
    }

    private static func extractErrorMessage(from data: Data, statusCode: Int) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
                return message
            }
            if let error = json["error"] as? String {
                return error
            }
        }
        if let body = String(data: data, encoding: .utf8), !body.isEmpty {
            return body
        }
        return "HTTP \(statusCode)"
    }
}

private extension JSONValue {
    var isTruthy: Bool {
        switch self {
        case .bool(let value): return value
        case .string(let value):
            let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !normalized.isEmpty && !["false", "no", "0"].contains(normalized)
        case .number(let value): return value != 0
        case .array, .object, .null: return false
        }
    }

    var userFacingString: String {
        switch self {
        case .string(let value): return value
        case .bool(let value): return value ? "true" : "false"
        case .number(let value): return String(value)
        case .null: return "null"
        case .array, .object: return String(describing: self)
        }
    }
}
