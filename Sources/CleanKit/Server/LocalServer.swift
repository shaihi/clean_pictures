import Foundation
import Network

/// Where the running app listens, written to `data/server.json` for `./clean scan` and `./clean delete`.
public struct ServerAddress: Codable, Sendable {
    public let port: UInt16
    public let token: String

    public func url(of page: WebPage, _ period: Period) -> URL {
        URL(string: "http://127.0.0.1:\(port)/\(page.rawValue)?period=\(period)&t=\(token)")!
    }

    static func file(in dataDirectory: URL) -> URL { dataDirectory.appendingPathComponent("server.json") }

    public static func load(from dataDirectory: URL) -> ServerAddress? {
        (try? Data(contentsOf: file(in: dataDirectory))).flatMap { try? JSON.decoder.decode(Self.self, from: $0) }
    }

    /// Readable by this user only, because the token allows deleting the approved list.
    func save(to dataDirectory: URL) throws {
        // Before writing, so that a folder that was empty is not taken for one of the app.
        try DataFolder.protect(dataDirectory)
        let url = Self.file(in: dataDirectory)
        try? FileManager.default.removeItem(at: url)
        guard FileManager.default.createFile(atPath: url.path, contents: try JSON.encoder.encode(self),
                                             attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
    }
}

/// Serves the pages on this Mac only.
public final class LocalServer: Sendable {
    private let router: Router
    private let dataDirectory: URL
    private let queue = DispatchQueue(label: "clean.server")
    /// Used again after a restart, so that whatever still has the old address keeps working.
    private let previous: ServerAddress?

    public init(engine: Engine, pages: [WebPage: Data]) {
        dataDirectory = engine.dataDirectory
        previous = ServerAddress.load(from: engine.dataDirectory).flatMap { $0.port > 1023 && $0.token.count >= 32 ? $0 : nil }
        router = Router(engine: engine, pages: pages, token: previous?.token ?? Self.makeToken())
    }

    /// Starts listening, on the previous port when it is free, and keeps running until the process ends.
    public func start() async throws -> ServerAddress {
        var port: UInt16?
        if let wanted = previous.flatMap({ NWEndpoint.Port(rawValue: $0.port) }) { port = try? await listen(on: wanted) }
        if port == nil { port = try await listen(on: .any) }
        await router.setPort(port!)
        let address = ServerAddress(port: port!, token: router.token)
        try address.save(to: dataDirectory)
        return address
    }

    private func listen(on wanted: NWEndpoint.Port) async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: wanted)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { connection in
            connection.start(queue: self.queue)
            self.receive(connection, Data())
        }
        return try await withCheckedThrowingContinuation { continuation in
            // Cleared after the first outcome, since a continuation may resume only once.
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: listener.port!.rawValue)
                case .failed(let error), .waiting(let error):
                    listener.stateUpdateHandler = nil
                    listener.cancel()
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    private func receive(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { data, _, finished, error in
            let buffer = buffer + (data ?? Data())
            switch HTTPRequest.parse(buffer) {
            case .request(let request):
                Task { self.send(await self.router.respond(to: request), on: connection) }
            case .invalid:
                self.send(.error(400, "Bad request"), on: connection)
            case .incomplete where finished || error != nil:
                connection.cancel()
            case .incomplete:
                self.receive(connection, buffer)
            }
        }
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: response.serialized(), completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func makeToken() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<4).map { _ in String(generator.next() as UInt64, radix: 36) }.joined()
    }
}
