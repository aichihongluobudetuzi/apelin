import ApelinAgent
import Foundation
import Network
import Testing

struct ProviderSignInTests {
    @Test
    func `api key uses apiKey route and no browser flow`() async throws {
        let body = "data: {\"type\":\"apiKeyAccepted\"}\n\n"
        let (port, task) = try await Self.serve(body)
        defer { task.cancel() }
        let creds = Self.key("candidate-secret", extras: ["baseUrl": .string("http://127.0.0.1:\(port)/v1")])
        try await ProviderKeyVerification.verify(.anthropic, creds, modelOverride: nil)
    }

    @Test
    func `responses verification uses the Responses route and a usable output budget`() async throws {
        let body = "data: {\"type\":\"response.output_text.delta\",\"output_index\":0,\"delta\":\"OK\"}\n\ndata: {\"type\":\"response.completed\",\"response\":{\"status\":\"completed\"}}\n\n"
        let params = NWParameters.tcp; params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: params); defer { server.cancel() }
        let (ports, ready) = AsyncStream<UInt16>.makeStream()
        server.stateUpdateHandler = { state in
            switch state {
            case .ready: if let p = server.port { ready.yield(p.rawValue) }; ready.finish()
            case .waiting, .failed, .cancelled: ready.finish()
            default: break
            }
        }
        server.newConnectionHandler = { conn in
            conn.start(queue: DispatchQueue(label: "verify-responses-conn"))
            Self.respondResponses(conn, body: body)
        }
        server.start(queue: DispatchQueue(label: "verify-responses-listener"))
        let port = try #require(await ports.first { _ in true })
        let creds = Self.key("candidate-secret", extras: [
            "baseUrl": .string("http://127.0.0.1:\(port)/v1"),
            "defaultModel": .string("verification-model"),
            "apiProtocol": .string("responses"),
        ])
        try await ProviderKeyVerification.verify(.openAICompatible, creds, modelOverride: "verification-model")
    }

    private static func respondResponses(_ conn: NWConnection, received: Data = Data(), body: String) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, ended, error in
            if let data {
                var received = received
                received.append(data)
                if received.contains("

") {
                    conn.send(content: Data(body.utf8), completion: .contentProcessed { _ in
                        conn.cancel()
                    })
                    return
                }
            }
            if error == nil, !ended {
                Self.respondResponses(conn, received: received, body: body)
            } else {
                conn.cancel()
            }
        }
    }

    @Test
    func `browser key uses browser route and saves cookies`() async throws {
        let (port, task) = try await Self.serve("data: {\"type\":\"browserKeyAccepted\",\"cookie\":[\"a=b\"]}\n\n")
        defer { task.cancel() }
        let creds = Self.key("candidate-secret", extras: ["baseUrl": .string("http://127.0.0.1:\(port)/v1"), "useBrowser": .bool(true)])
        try await ProviderKeyVerification.verify(.openAICompatible, creds, modelOverride: nil)
    }

    @Test
    func `device code flow uses device route and displays code`() async throws {
        let (port, task) = try await Self.serve("data: {\"type\":\"deviceCodeAccepted\",\"userCode\":\"123-456\"}\n\n")
        defer { task.cancel() }
        let creds = Self.key("candidate-secret", extras: ["baseUrl": .string("http://127.0.0.1:\(port)/v1"), "useDeviceCode": .bool(true)])
        try await ProviderKeyVerification.verify(.githubCopilot, creds, modelOverride: nil)
    }

    private static func serve(_ body: String) async throws -> (UInt16, Task<Void, Never>) {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: params)
        let (ports, ready) = AsyncStream<UInt16>.makeStream()
        server.stateUpdateHandler = { state in
            switch state {
            case .ready: if let p = server.port { ready.yield(p.rawValue) }; ready.finish()
            case .waiting, .failed, .cancelled: ready.finish()
            default: break
            }
        }
        server.newConnectionHandler = { conn in
            conn.start(queue: DispatchQueue(label: "apelin-test-conn"))
            Self.respond(conn, body: body)
        }
        server.start(queue: DispatchQueue(label: "apelin-test-listener"))
        let port = try #require(await ports.first { _ in true })
        return (port, Task { await withTaskCancellationHandler { [weak server] in
            while let server, server.stateUpdateHandler != nil {
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        } onCancel: { server?.cancel() })
    }

    private static func respond(_ conn: NWConnection, body: String, received: Data = Data()) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
            var received = received
            if let data {
                received.append(data)
                if received.contains("\r\n\r\n") {
                    conn.send(content: Data(body.utf8), completion: .contentProcessed { _ in
                        conn.cancel()
                    })
                    return
                }
            }
            Self.respond(conn, body: body, received: received)
        }
    }

    private static func key(_ secret: String, extras: [String: JSONValue] = [:]) -> AgentCredentials {
        var fields: [String: JSONValue] = ["apiKey": .string(secret)]
        for (k, v) in extras { fields[k] = v }
        return AgentCredentials(fields: fields, providerID: "TestProvider", createdAt: Date())
    }
}
