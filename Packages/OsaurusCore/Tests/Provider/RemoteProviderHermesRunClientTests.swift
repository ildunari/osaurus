import Foundation
import Testing

@testable import OsaurusCore

@Suite("Hermes run API client", .serialized)
struct RemoteProviderHermesRunClientTests {
    @Test func runSSEParser_decodesLifecycleToolApprovalAndCompletionEvents() throws {
        var parser = HermesRunSSEParser()
        let payload = """
        : keepalive
        data: {"event":"message.delta","run_id":"run_1","delta":"hel"}

        data: {"event":"tool.started","run_id":"run_1","tool":"terminal","preview":"ls"}

        data: {"event":"tool.completed","run_id":"run_1","tool":"terminal","error":false,"duration":0.125}

        data: {"event":"reasoning.available","run_id":"run_1","text":"thinking"}

        data: {"event":"approval.request","run_id":"run_1","choices":["once","session","always","deny"],"tool":"fs"}

        data: {"event":"run.completed","run_id":"run_1","output":"hello","usage":{"input_tokens":2,"output_tokens":3,"total_tokens":5}}

        """

        let events = try parser.append(Data(payload.utf8))

        #expect(events.map(\.event) == [
            "message.delta",
            "tool.started",
            "tool.completed",
            "reasoning.available",
            "approval.request",
            "run.completed",
        ])
        #expect(events[0].delta == "hel")
        #expect(events[1].tool == "terminal")
        #expect(events[2].error == .bool(false))
        #expect(events[2].duration == 0.125)
        #expect(events[3].text == "thinking")
        #expect(events[4].choices == ["once", "session", "always", "deny"])
        #expect(events[5].output == "hello")
        #expect(events[5].usage?["total_tokens"] == 5)
    }

    @Test func fetchCapabilityInventories_decodesReadOnlySkillsAndToolsets() async throws {
        let seen = HermesRunSeenPaths()
        let client = makeClient { request in
            let path = request.url?.path ?? ""
            seen.append(path)
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer hermes-token")
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
            switch path {
            case "/v1/capabilities":
                return (200, Data(#"{"object":"hermes.api_server.capabilities","platform":"hermes-agent","model":"coding","auth":{"type":"bearer","required":false},"runtime":{"mode":"server_agent","tool_execution":"server","split_runtime":false,"description":"Tools execute on the Hermes host"},"features":{"skills_api":true,"run_events_sse":true,"memory_write_api":false},"endpoints":{"skills":{"method":"GET","path":"/v1/skills"},"toolsets":{"method":"GET","path":"/v1/toolsets"}}}"#.utf8), ["Content-Type": "application/json"])
            case "/v1/skills":
                return (200, Data(#"{"object":"list","data":[{"name":"research","description":"Research skill","category":"research-analysis"}]}"#.utf8), ["Content-Type": "application/json"])
            case "/v1/toolsets":
                return (200, Data(#"{"object":"list","platform":"api_server","data":[{"name":"browser","label":"Browser","description":"Browser tools","enabled":true,"configured":true,"tools":["browser_navigate","browser_snapshot"]},{"name":"cronjob","label":"Cron","description":"Scheduled jobs","enabled":false,"configured":false,"tools":[]}]}"#.utf8), ["Content-Type": "application/json"])
            default:
                Issue.record("unexpected path: \(path)")
                return (404, Data(#"{"error":{"message":"not found"}}"#.utf8), ["Content-Type": "application/json"])
            }
        }

        let capabilities = try await client.fetchCapabilities()
        let skills = try await client.fetchSkills()
        let toolsets = try await client.fetchToolsets()

        #expect(capabilities.platform == "hermes-agent")
        #expect(capabilities.runtime?.tool_execution == "server")
        #expect(capabilities.features?["skills_api"] == .bool(true))
        #expect(capabilities.features?["memory_write_api"] == .bool(false))
        #expect(capabilities.endpoints?["toolsets"]?.path == "/v1/toolsets")
        #expect(skills.data.first?.name == "research")
        #expect(skills.data.first?.category == "research-analysis")
        #expect(toolsets.platform == "api_server")
        #expect(toolsets.data.first?.name == "browser")
        #expect(toolsets.data.first?.enabled == true)
        #expect(toolsets.data.first?.tools == ["browser_navigate", "browser_snapshot"])
        #expect(seen.snapshot() == ["/v1/capabilities", "/v1/skills", "/v1/toolsets"])
    }

    @Test func fetchCapabilityInventories_toleratesPartialReadOnlyInventoryPayloads() throws {
        let skills = try JSONDecoder().decode(
            HermesSkillsResponse.self,
            from: Data(#"{"object":"list"}"#.utf8)
        )
        let toolsets = try JSONDecoder().decode(
            HermesToolsetsResponse.self,
            from: Data(#"{"object":"list","platform":"api_server","data":[{"name":"browser"},{"label":"Broken but harmless"}]}"#.utf8)
        )

        #expect(skills.data.isEmpty)
        #expect(toolsets.data.count == 2)
        #expect(toolsets.data[0].name == "browser")
        #expect(toolsets.data[0].enabled == false)
        #expect(toolsets.data[0].configured == false)
        #expect(toolsets.data[0].tools == [])
        #expect(toolsets.data[1].name == nil)
        #expect(toolsets.data[1].label == "Broken but harmless")
    }

    @Test func startRun_postsInputModelSessionAndAuth() async throws {
        let client = makeClient { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/v1/runs")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer hermes-token")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")

            let bodyData = request.hermesRunHTTPBodyStreamData ?? request.httpBody ?? Data()
            let payload = try JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
            #expect(payload?["model"] as? String == "coding")
            #expect(payload?["session_id"] as? String == "session-1")
            let input = try #require(payload?["input"] as? [[String: Any]])
            #expect(input.map { $0["role"] as? String } == ["system", "user"])
            #expect(input.last?["content"] as? String == "run this")

            return (202, Data(#"{"run_id":"run_abc","status":"started"}"#.utf8), ["Content-Type": "application/json"])
        }

        let response = try await client.startRun(
            messages: [
                ChatMessage(role: "system", content: "be brief"),
                ChatMessage(role: "user", content: "run this"),
            ],
            parameters: GenerationParameters(temperature: 0, maxTokens: 32, sessionId: "session-1"),
            requestedModel: "hermes/coding"
        )

        #expect(response == HermesRunStartResponse(run_id: "run_abc", status: "started"))
    }

    @Test func streamRunText_yieldsDeltasWithoutDuplicatingCompletedOutput() async throws {
        let client = makeClient { request in
            switch request.url?.path {
            case "/v1/runs":
                return (202, Data(#"{"run_id":"run_stream","status":"started"}"#.utf8), ["Content-Type": "application/json"])
            case "/v1/runs/run_stream/events":
                let body = ": keepalive\n\n"
                    + "data: {\"event\":\"message.delta\",\"run_id\":\"run_stream\",\"delta\":\"hel\"}\n\n"
                    + "data: {\"event\":\"message.delta\",\"run_id\":\"run_stream\",\"delta\":\"lo\"}\n\n"
                    + "data: {\"event\":\"run.completed\",\"run_id\":\"run_stream\",\"output\":\"hello\"}\n\n"
                    + ": stream closed\n\n"
                return (200, Data(body.utf8), ["Content-Type": "text/event-stream"])
            default:
                Issue.record("unexpected path: \(request.url?.path ?? "nil")")
                return (404, Data(#"{"error":{"message":"not found"}}"#.utf8), ["Content-Type": "application/json"])
            }
        }

        let stream = try await client.streamRunText(
            messages: [ChatMessage(role: "user", content: "say hello")],
            parameters: GenerationParameters(temperature: 0, maxTokens: 32, sessionId: "session-stream"),
            requestedModel: "hermes/coding"
        )
        var chunks: [String] = []
        for try await chunk in stream {
            chunks.append(chunk)
        }

        #expect(chunks == ["hel", "lo"])
    }

    @Test func streamRunText_mapsReasoningAndToolProgressToSentinels() async throws {
        let client = makeClient { request in
            switch request.url?.path {
            case "/v1/runs":
                return (202, Data(#"{"run_id":"run_progress","status":"started"}"#.utf8), ["Content-Type": "application/json"])
            case "/v1/runs/run_progress/events":
                let body = "data: {\"event\":\"reasoning.available\",\"run_id\":\"run_progress\",\"text\":\"thinking\"}\n\n"
                    + "data: {\"event\":\"tool.started\",\"run_id\":\"run_progress\",\"tool\":\"terminal\",\"preview\":\"date\"}\n\n"
                    + "data: {\"event\":\"tool.completed\",\"run_id\":\"run_progress\",\"tool\":\"terminal\",\"error\":false}\n\n"
                    + "data: {\"event\":\"tool.started\",\"run_id\":\"run_progress\",\"tool\":\"terminal\",\"preview\":\"pwd\"}\n\n"
                    + "data: {\"event\":\"tool.completed\",\"run_id\":\"run_progress\",\"tool\":\"terminal\",\"error\":true}\n\n"
                    + "data: {\"event\":\"run.completed\",\"run_id\":\"run_progress\",\"output\":\"done\"}\n\n"
                return (200, Data(body.utf8), ["Content-Type": "text/event-stream"])
            default:
                Issue.record("unexpected path: \(request.url?.path ?? "nil")")
                return (404, Data(#"{"error":{"message":"not found"}}"#.utf8), ["Content-Type": "application/json"])
            }
        }

        let stream = try await client.streamRunText(
            messages: [ChatMessage(role: "user", content: "progress")],
            parameters: GenerationParameters(temperature: 0, maxTokens: 32, sessionId: "session-progress"),
            requestedModel: "hermes/coding"
        )
        var chunks: [String] = []
        for try await chunk in stream {
            chunks.append(chunk)
        }

        #expect(StreamingReasoningHint.decode(chunks[0]) == "thinking")
        #expect(StreamingToolHint.decode(chunks[1]) == "terminal")
        let firstDone = try #require(StreamingToolHint.decodeDone(chunks[2]))
        #expect(firstDone.name == "terminal")
        #expect(firstDone.callId == "run_progress-terminal-1")
        #expect(firstDone.result == "Completed")
        #expect(StreamingToolHint.decode(chunks[3]) == "terminal")
        let secondDone = try #require(StreamingToolHint.decodeDone(chunks[4]))
        #expect(secondDone.name == "terminal")
        #expect(secondDone.callId == "run_progress-terminal-2")
        #expect(secondDone.result == "Error")
        #expect(chunks[5] == "done")
    }

    @Test func approvalAndStopPostExpectedRunControlRequests() async throws {
        let seen = HermesRunSeenPaths()
        let client = makeClient { request in
            let path = request.url?.path ?? ""
            seen.append(path)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer hermes-token")
            switch path {
            case "/v1/runs/run_abc/approval":
                let bodyData = request.hermesRunHTTPBodyStreamData ?? request.httpBody ?? Data()
                let payload = try JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
                #expect(payload?["choice"] as? String == "session")
                #expect(payload?["resolve_all"] as? Bool == true)
                return (
                    200,
                    Data(#"{"object":"hermes.run.approval_response","run_id":"run_abc","choice":"session","resolved":1}"#.utf8),
                    ["Content-Type": "application/json"]
                )
            case "/v1/runs/run_abc/stop":
                return (200, Data(#"{"run_id":"run_abc","status":"stopping"}"#.utf8), ["Content-Type": "application/json"])
            default:
                Issue.record("unexpected path: \(path)")
                return (404, Data(#"{"error":{"message":"not found"}}"#.utf8), ["Content-Type": "application/json"])
            }
        }

        let approval = try await client.approveRun(runId: "run_abc", choice: "session", resolveAll: true)
        let stop = try await client.stopRun(runId: "run_abc")

        #expect(approval.choice == "session")
        #expect(approval.resolved == 1)
        #expect(stop.status == "stopping")
        #expect(seen.snapshot() == ["/v1/runs/run_abc/approval", "/v1/runs/run_abc/stop"])
    }

    private func makeClient(
        handler: @escaping @Sendable (URLRequest) throws -> (Int, Data, [String: String])
    ) -> HermesRunAPIClient {
        HermesRunURLProtocol.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HermesRunURLProtocol.self]
        let provider = RemoteProvider(
            name: "Hermes",
            host: "localhost",
            providerProtocol: .http,
            port: 8642,
            basePath: "/v1",
            authType: .apiKey,
            providerType: .hermes
        )
        return HermesRunAPIClient(
            provider: provider,
            headers: ["Authorization": "Bearer hermes-token"],
            session: URLSession(configuration: config)
        )
    }
}

private final class HermesRunSeenPaths: @unchecked Sendable {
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

private final class HermesRunURLProtocol: URLProtocol, @unchecked Sendable {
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
    var hermesRunHTTPBodyStreamData: Data? {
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
