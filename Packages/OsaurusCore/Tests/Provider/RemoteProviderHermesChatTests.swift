import Foundation
import Testing

@testable import OsaurusCore

@Suite("Hermes remote provider chat", .serialized)
struct RemoteProviderHermesChatTests {
    @Test func generateOneShot_postsOpenAICompatibleChatToHermesEndpoint() async throws {
        let provider = RemoteProvider(
            name: "Hermes",
            host: "localhost",
            providerProtocol: .http,
            port: 8642,
            basePath: "/v1",
            authType: .apiKey,
            providerType: .hermes
        )
        let session = Self.makeSession { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/chat/completions")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer hermes-token")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")

            let bodyData = request.httpBodyStreamData ?? request.httpBody ?? Data()
            let payload = try JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
            #expect(payload?["model"] as? String == "coding")
            #expect(payload?["stream"] as? Bool == false)
            let messages = try #require(payload?["messages"] as? [[String: Any]])
            #expect(messages.first?["role"] as? String == "user")
            #expect(messages.first?["content"] as? String == "ping")

            return (
                200,
                Data(#"{"id":"chatcmpl-hermes-test","object":"chat.completion","created":1781917200,"model":"coding","choices":[{"index":0,"message":{"role":"assistant","content":"pong from Hermes"},"finish_reason":"stop"}],"usage":{"prompt_tokens":1,"completion_tokens":3,"total_tokens":4}}"#.utf8),
                ["Content-Type": "application/json"]
            )
        }

        let service = RemoteProviderService(
            provider: provider,
            models: ["coding"],
            resolvedHeaders: ["Authorization": "Bearer hermes-token"],
            urlSession: session
        )

        let result = try await service.generateOneShot(
            messages: [ChatMessage(role: "user", content: "ping")],
            parameters: GenerationParameters(temperature: 0, maxTokens: 32, sessionId: "hermes-chat-test"),
            requestedModel: "hermes/coding"
        )

        #expect(result == "pong from Hermes")
    }

    @Test func streamDeltas_usesHermesRunsRuntimeEndpoint() async throws {
        let recorder = HermesChatSeenPaths()
        let service = Self.makeService { request in
            let path = request.url?.path ?? ""
            recorder.append(path)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer hermes-token")
            switch path {
            case "/v1/runs":
                #expect(request.httpMethod == "POST")
                let bodyData = request.httpBodyStreamData ?? request.httpBody ?? Data()
                let payload = try JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
                #expect(payload?["model"] as? String == "coding")
                #expect(payload?["session_id"] as? String == "hermes-stream-test")
                return (202, Data(#"{"run_id":"run_stream","status":"started"}"#.utf8), ["Content-Type": "application/json"])
            case "/v1/runs/run_stream/events":
                #expect(request.httpMethod == "GET")
                #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
                let body = ": keepalive\n\n"
                    + "data: {\"event\":\"message.delta\",\"run_id\":\"run_stream\",\"delta\":\"Hermes \"}\n\n"
                    + "data: {\"event\":\"message.delta\",\"run_id\":\"run_stream\",\"delta\":\"stream\"}\n\n"
                    + "data: {\"event\":\"run.completed\",\"run_id\":\"run_stream\",\"output\":\"Hermes stream\"}\n\n"
                return (200, Data(body.utf8), ["Content-Type": "text/event-stream"])
            default:
                Issue.record("unexpected path: \(path)")
                return (404, Data(#"{"error":{"message":"not found"}}"#.utf8), ["Content-Type": "application/json"])
            }
        }

        let stream = try await service.streamDeltas(
            messages: [ChatMessage(role: "user", content: "stream please")],
            parameters: GenerationParameters(temperature: 0, maxTokens: 32, sessionId: "hermes-stream-test"),
            requestedModel: "hermes/coding",
            stopSequences: []
        )
        var chunks: [String] = []
        for try await chunk in stream {
            chunks.append(chunk)
        }

        #expect(chunks == ["Hermes ", "stream"])
        #expect(recorder.snapshot() == ["/v1/runs", "/v1/runs/run_stream/events"])
    }

    @Test func respondWithTools_delegatesToolLoopToHermesRunsRuntime() async throws {
        let recorder = HermesChatSeenPaths()
        let service = Self.makeService { request in
            let path = request.url?.path ?? ""
            recorder.append(path)
            switch path {
            case "/v1/runs":
                return (202, Data(#"{"run_id":"run_tools","status":"started"}"#.utf8), ["Content-Type": "application/json"])
            case "/v1/runs/run_tools/events":
                let body = "data: {\"event\":\"tool.started\",\"run_id\":\"run_tools\",\"tool\":\"terminal\",\"preview\":\"date\"}\n\n"
                    + "data: {\"event\":\"tool.completed\",\"run_id\":\"run_tools\",\"tool\":\"terminal\",\"error\":false}\n\n"
                    + "data: {\"event\":\"run.completed\",\"run_id\":\"run_tools\",\"output\":\"server-side tool result\"}\n\n"
                return (200, Data(body.utf8), ["Content-Type": "text/event-stream"])
            default:
                Issue.record("unexpected path: \(path)")
                return (404, Data(#"{"error":{"message":"not found"}}"#.utf8), ["Content-Type": "application/json"])
            }
        }

        let result = try await service.respondWithTools(
            messages: [ChatMessage(role: "user", content: "use a tool")],
            parameters: GenerationParameters(temperature: 0, maxTokens: 32, sessionId: "hermes-tools-test"),
            stopSequences: [],
            tools: [Tool(type: "function", function: ToolFunction(name: "local_should_not_run", description: nil, parameters: nil))],
            toolChoice: Optional<ToolChoiceOption>.none,
            requestedModel: "hermes/coding"
        )

        #expect(result == "server-side tool result")
        #expect(recorder.snapshot() == ["/v1/runs", "/v1/runs/run_tools/events"])
    }

    private static func makeService(
        handler: @escaping @Sendable (URLRequest) throws -> (Int, Data, [String: String])
    ) -> RemoteProviderService {
        let provider = RemoteProvider(
            name: "Hermes",
            host: "localhost",
            providerProtocol: .http,
            port: 8642,
            basePath: "/v1",
            authType: .apiKey,
            providerType: .hermes
        )
        return RemoteProviderService(
            provider: provider,
            models: ["coding"],
            resolvedHeaders: ["Authorization": "Bearer hermes-token"],
            urlSession: makeSession(handler: handler)
        )
    }

    private static func makeSession(
        handler: @escaping @Sendable (URLRequest) throws -> (Int, Data, [String: String])
    ) -> URLSession {
        HermesChatURLProtocol.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HermesChatURLProtocol.self]
        return URLSession(configuration: config)
    }
}

private final class HermesChatSeenPaths: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [String] = []

    func append(_ path: String) {
        lock.lock()
        paths.append(path)
        lock.unlock()
    }

    func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return paths
    }
}

private final class HermesChatURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (Int, Data, [String: String]))?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (status, data, headers) = try handler(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: nil,
                headerFields: headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private extension URLRequest {
    var httpBodyStreamData: Data? {
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return data
    }
}
