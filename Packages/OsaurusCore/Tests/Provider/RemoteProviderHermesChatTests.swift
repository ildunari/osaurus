import Foundation
import Testing

@testable import OsaurusCore

@Suite("Hermes remote provider chat")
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

    private static func makeSession(
        handler: @escaping @Sendable (URLRequest) throws -> (Int, Data, [String: String])
    ) -> URLSession {
        HermesChatURLProtocol.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HermesChatURLProtocol.self]
        return URLSession(configuration: config)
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
