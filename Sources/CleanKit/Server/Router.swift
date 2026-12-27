import Foundation

/// Answers the requests of the review page and of the command line.
actor Router {
    nonisolated let token: String
    private let engine: Engine
    private let page: Data
    private var port: UInt16 = 0
    /// Videos being prepared, so that asking twice does not export twice.
    private var exports: [URL: Task<Void, Error>] = [:]

    init(engine: Engine, page: Data, token: String) {
        self.engine = engine; self.page = page; self.token = token
    }

    func setPort(_ port: UInt16) { self.port = port }

    private struct YearBody: Decodable { let year: Int }
    private struct DecideBody: Decodable { let year: Int; let decisions: [Decision] }
    private struct ApproveBody: Decodable { let year: Int; let delete: [Int] }
    private struct UndecideBody: Decodable { let year: Int; let ids: [Int] }

    func respond(to request: HTTPRequest) async -> HTTPResponse {
        // The host check stops other websites from reaching this server through a rebound name.
        guard ["127.0.0.1:\(port)", "localhost:\(port)"].contains(request.headers["host"] ?? ""),
              (request.headers["x-token"] ?? request.query["t"]) == token
        else { return .error(403, "Open this page from the Clean Pictures app.") }
        do {
            return try await route(request)
        } catch is DecodingError {
            return .error(400, "The request was not understood.")
        } catch let error as EngineError {
            return .error(409, error.localizedDescription)
        } catch {
            return .error(500, (error as? FilterError)?.description ?? error.localizedDescription)
        }
    }

    private func route(_ request: HTTPRequest) async throws -> HTTPResponse {
        switch (request.method, request.path) {
        case ("GET", "/review"):
            return HTTPResponse(type: "text/html; charset=utf-8", headers: ["Cache-Control": "no-store"], body: page)
        case ("GET", "/api/review"):
            return try .json(try review(try year(request)).model())
        case ("GET", "/api/names"):
            return try .json(try await names(request))
        case ("GET", "/api/status"):
            return try .json(try await engine.overview())
        case ("GET", "/preview"), ("GET", "/large"), ("GET", "/video"):
            return try await media(request)
        case ("POST", "/api/decide"):
            let body = try JSON.decoder.decode(DecideBody.self, from: request.body)
            try review(body.year).decide(body.decisions)
            return try .json(["ok": true])
        case ("POST", "/api/undecide"):
            let body = try JSON.decoder.decode(UndecideBody.self, from: request.body)
            try review(body.year).undecide(Set(body.ids))
            return try .json(["ok": true])
        case ("POST", "/api/approve"):
            let body = try JSON.decoder.decode(ApproveBody.self, from: request.body)
            let approval = try review(body.year).approve(seen: Set(body.delete))
            return try .json(["approved": body.delete.count, "total": approval.decisions.count])
        case ("POST", "/api/scan"):
            return try .json(["message": try await engine.scan(try bodyYear(request))])
        case ("POST", "/api/delete"):
            return try .json(["message": try await engine.delete(try bodyYear(request))])
        default:
            return .error(404, "Not found")
        }
    }

    /// Original filenames by item number, for the items the page is showing.
    private func names(_ request: HTTPRequest) async throws -> [String: String] {
        let wanted = Set((request.query["ids"] ?? "").split(separator: ",").compactMap { Int($0) })
        let items = try engine.store(try year(request)).scan()?.items.filter { wanted.contains($0.id) } ?? []
        let names = try await engine.library.filenames(items.map(\.localId))
        return Dictionary(uniqueKeysWithValues: items.compactMap { item in
            names[item.localId].map { (String(item.id), $0) }
        })
    }

    private func media(_ request: HTTPRequest) async throws -> HTTPResponse {
        let store = engine.store(try year(request))
        guard let id = request.query["id"].flatMap(Int.init),
              let item = try store.scan()?.items.first(where: { $0.id == id })
        else { return .error(404, "Unknown item") }
        let range = request.headers["range"]
        switch request.path {
        case "/preview":
            return try .file(store.preview(id), type: "image/jpeg", range: range)
        case "/large":
            let file = store.media.appendingPathComponent("\(id).jpg")
            if !FileManager.default.fileExists(atPath: file.path) {
                try ImageFile.save(try await engine.library.preview(item.localId, maxPixels: 2400), to: file, quality: 0.85)
            }
            return try .file(file, type: "image/jpeg", range: range)
        default:
            let file = store.media.appendingPathComponent("\(id).mp4")
            if !FileManager.default.fileExists(atPath: file.path) {
                try await export(item, to: file)
            }
            return try .file(file, type: "video/mp4", range: range)
        }
    }

    private func export(_ item: Item, to file: URL) async throws {
        if let running = exports[file] { return try await running.value }
        let library = engine.library
        let task = Task {
            // Exported under another name first, so a half-written video is never served.
            let partial = file.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString).mp4")
            try await library.exportVideo(item.localId, to: partial)
            try FileManager.default.moveItem(at: partial, to: file)
        }
        exports[file] = task
        defer { exports[file] = nil }
        try await task.value
    }

    private func review(_ year: Int) -> ReviewCommands {
        ReviewCommands(store: engine.store(year), lessons: engine.lessons)
    }

    private func year(_ request: HTTPRequest) throws -> Int {
        guard let year = request.query["year"].flatMap(Int.init) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "year"))
        }
        return year
    }

    private func bodyYear(_ request: HTTPRequest) throws -> Int {
        try JSON.decoder.decode(YearBody.self, from: request.body).year
    }
}
