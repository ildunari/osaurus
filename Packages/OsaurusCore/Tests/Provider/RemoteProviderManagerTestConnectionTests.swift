//
//  RemoteProviderManagerTestConnectionTests.swift
//  OsaurusCoreTests
//

import Foundation
import Testing

@testable import OsaurusCore

@Suite(.serialized)
@MainActor
struct RemoteProviderManagerTestConnectionTests {
    @Test func testConnectionUsesManualModelsWhenModelsEndpointIsMissing() async throws {
        try await RemoteProviderTestLock.shared.run {
            let manager = RemoteProviderManager.shared
            defer { manager._testRemoveProviders(ids: []) }

            manager.testConnectionTransportOverride = { request in
                #expect(request.url?.absoluteString == "https://api.example.test/v1/models")
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 404,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (Data(#"{"error":{"message":"not found"}}"#.utf8), response)
            }

            let models = try await manager.testConnection(
                host: "api.example.test",
                providerProtocol: .https,
                port: nil,
                basePath: "/v1",
                authType: .none,
                providerType: .openaiLegacy,
                apiKey: nil,
                headers: [:],
                manualModelIds: [" direct-chat ", "DIRECT-CHAT", ""]
            )

            #expect(models == ["direct-chat"])
        }
    }

    @Test func hermesTestConnectionUsesDiscoveryAndBearerAuth() async throws {
        try await RemoteProviderTestLock.shared.run {
            let manager = RemoteProviderManager.shared
            defer { manager._testRemoveProviders(ids: []) }
            var seenPaths: [String] = []

            manager.testConnectionTransportOverride = { request in
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer hermes-token")
                let path = try #require(request.url?.path)
                seenPaths.append(path)
                switch path {
                case "/health":
                    return try response(path: path, body: #"{"status":"ok","platform":"hermes-agent"}"#)
                case "/v1/capabilities":
                    return try response(
                        path: path,
                        body: #"{"platform":"hermes-agent","model":"coding","features":{"run_submission":true}}"#
                    )
                case "/v1/models":
                    return try response(
                        path: path,
                        body: #"{"object":"list","data":[{"id":"coding","object":"model","owned_by":"hermes"}]}"#
                    )
                default:
                    Issue.record("unexpected path: \(path)")
                    return try response(path: path, status: 404, body: #"{"error":{"message":"not found"}}"#)
                }
            }

            let models = try await manager.testConnection(
                host: "localhost",
                providerProtocol: .http,
                port: 8642,
                basePath: "/v1",
                authType: .apiKey,
                providerType: .hermes,
                apiKey: "hermes-token",
                headers: [:]
            )

            #expect(seenPaths == ["/health", "/v1/capabilities", "/v1/models"])
            #expect(models == ["coding"])
        }
    }

    @Test func hermesTestConnectionFailureIncludesEndpointMessage() async throws {
        try await RemoteProviderTestLock.shared.run {
            let manager = RemoteProviderManager.shared
            defer { manager._testRemoveProviders(ids: []) }

            manager.testConnectionTransportOverride = { request in
                let path = try #require(request.url?.path)
                switch path {
                case "/health":
                    return try response(path: path, body: #"{"status":"ok"}"#)
                case "/v1/capabilities":
                    return try response(
                        path: path,
                        status: 503,
                        body: #"{"error":{"message":"Hermes is warming up"}}"#
                    )
                default:
                    return try response(path: path, status: 404, body: #"{"error":{"message":"not found"}}"#)
                }
            }

            do {
                _ = try await manager.testConnection(
                    host: "localhost",
                    providerProtocol: .http,
                    port: 8642,
                    basePath: "/v1",
                    authType: .apiKey,
                    providerType: .hermes,
                    apiKey: "hermes-token",
                    headers: [:]
                )
                Issue.record("Hermes test connection should fail on capabilities error")
            } catch let error as RemoteProviderError {
                #expect(error.localizedDescription.contains("Hermes capabilities check failed"))
                #expect(error.localizedDescription.contains("Hermes is warming up"))
            }
        }
    }

    private func response(path: String, status: Int = 200, body: String) throws -> (Data, URLResponse) {
        let url = try #require(URL(string: "http://localhost:8642\(path)"))
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (Data(body.utf8), response)
    }
}
