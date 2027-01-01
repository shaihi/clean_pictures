import Foundation

/// Answers the requests of the pages and of the command line.
actor Router {
    nonisolated let token: String
    private let engine: Engine
    private let pages: [WebPage: Data]
    private var port: UInt16 = 0
    /// Videos being prepared, so that asking twice does not export twice.
    private var exports: [URL: Task<Void, Error>] = [:]
    /// Periods whose videos are being fetched ahead of the review.
    private var fetching: [Period: Task<Void, Never>] = [:]
    private static let parallelFetches = 3

    init(engine: Engine, pages: [WebPage: Data], token: String) {
        self.engine = engine; self.pages = pages; self.token = token
    }

    func setPort(_ port: UInt16) { self.port = port }

    private struct PeriodBody: Decodable { let period: Period }
    private struct DecideBody: Decodable { let period: Period; let decisions: [Decision] }
    private struct ApproveBody: Decodable { let period: Period; let delete: [Int] }
    private struct UndecideBody: Decodable { let period: Period; let ids: [Int] }
    private struct ChooseBody: Decodable { let period: Period; let ids: [Int]; let hide: Bool }
    private struct PassBody: Decodable { let period: Period; let seen: [Int] }

    func respond(to request: HTTPRequest) async -> HTTPResponse {
        // The host check stops other websites from reaching this server through a rebound name.
        guard ["127.0.0.1:\(port)", "localhost:\(port)"].contains(request.headers["host"] ?? ""),
              (request.headers["x-token"] ?? request.query["t"]) == token
        else { return .error(403, "Open this page from the Clean Pictures app.") }
        do {
            return try await route(request)
        } catch is DecodingError {
            return .error(400, "The request was not understood.")
        } catch let error as PrivacyError {
            return .error(409, error.localizedDescription)
        } catch let error as EngineError {
            return .error(409, error.localizedDescription)
        } catch {
            return .error(500, (error as? FilterError)?.description ?? error.localizedDescription)
        }
    }

    private func route(_ request: HTTPRequest) async throws -> HTTPResponse {
        switch (request.method, request.path) {
        case ("GET", "/review"), ("GET", "/check"):
            guard let page = WebPage(rawValue: String(request.path.dropFirst())).flatMap({ pages[$0] }) else { return .error(404, "Not found") }
            return HTTPResponse(type: "text/html; charset=utf-8", headers: ["Cache-Control": "no-store"], body: page)
        case ("GET", "/api/check"):
            return try .json(try check(try period(request)).model())
        case ("POST", "/api/check/choose"):
            let body = try JSON.decoder.decode(ChooseBody.self, from: request.body)
            try check(body.period).choose(body.ids, hide: body.hide)
            return try .json(["ok": true])
        case ("POST", "/api/check/pass"):
            let body = try JSON.decoder.decode(PassBody.self, from: request.body)
            try check(body.period).pass(seen: Set(body.seen))
            return try .json(["ok": true])
        case ("GET", "/api/review"):
            let model = try review(try period(request)).model()
            fetchVideos(of: model)
            return try .json(model)
        case ("GET", "/api/names"):
            return try .json(try await names(request))
        case ("GET", "/api/status"):
            return try .json(try await engine.overview())
        case ("GET", "/preview"), ("GET", "/frames"), ("GET", "/large"), ("GET", "/video"):
            return try await media(request)
        case ("POST", "/api/decide"):
            let body = try JSON.decoder.decode(DecideBody.self, from: request.body)
            guard Set(body.decisions.map(\.id)).count == body.decisions.count else {
                return .error(400, "The request was not understood.")
            }
            try review(body.period).decide(body.decisions)
            return try .json(["ok": true])
        case ("POST", "/api/undecide"):
            let body = try JSON.decoder.decode(UndecideBody.self, from: request.body)
            try review(body.period).undecide(Set(body.ids))
            return try .json(["ok": true])
        case ("POST", "/api/approve"):
            let body = try JSON.decoder.decode(ApproveBody.self, from: request.body)
            let approval = try review(body.period).approve(seen: Set(body.delete))
            return try .json(["approved": body.delete.count, "total": approval.decisions.count])
        case ("POST", "/api/scan"):
            return try .json(["message": try await engine.scan(try bodyPeriod(request))])
        case ("POST", "/api/delete"):
            return try .json(["message": try await engine.delete(try bodyPeriod(request))])
        default:
            return .error(404, "Not found")
        }
    }

    /// Original filenames by item number, for the items the page is showing.
    private func names(_ request: HTTPRequest) async throws -> [String: String] {
        let wanted = Set((request.query["ids"] ?? "").split(separator: ",").compactMap { Int($0) })
        let items = try engine.store(try period(request)).scan()?.items.filter { wanted.contains($0.id) } ?? []
        let names = try await engine.library.filenames(items.map(\.localId))
        return Dictionary(uniqueKeysWithValues: items.compactMap { item in
            names[item.localId].map { (String(item.id), $0) }
        })
    }

    private func media(_ request: HTTPRequest) async throws -> HTTPResponse {
        let store = engine.store(try period(request))
        guard let id = request.query["id"].flatMap(Int.init),
              let item = try store.scan()?.items.first(where: { $0.id == id })
        else { return .error(404, "Unknown item") }
        let range = request.headers["range"]
        switch request.path {
        case "/preview":
            return try .file(store.preview(id), type: "image/jpeg", range: range)
        case "/frames":
            return try .file(VideoInstructions.picture(of: item, store: store), type: "image/jpeg", range: range)
        case "/large":
            let file = store.media.appendingPathComponent("\(id).jpg")
            if !FileManager.default.fileExists(atPath: file.path) {
                try ImageFile.save(try await engine.library.preview(item.localId, maxPixels: 2400), to: file, quality: 0.85)
            }
            return try .file(file, type: "image/jpeg", range: range)
        default:
            return try .file(try await video(item, in: store), type: "video/mp4", range: range)
        }
    }

    /// Fetching a long video from iCloud can take minutes, so all of them are fetched as soon as the
    /// review opens, those still to review first. A video on screen is asked for separately and does not wait.
    private func fetchVideos(of model: ReviewModel) {
        guard fetching[model.period] == nil else { return }
        let store = engine.store(model.period)
        let cards = model.groups.flatMap(\.cards).filter(\.video)
        let ids = (cards.filter { $0.decided == nil } + cards.filter { $0.decided != nil }).map(\.id)
        guard !ids.isEmpty, let scan = try? store.scan() else { return }
        let items = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.id, $0) })
        fetching[model.period] = Task {
            await withTaskGroup(of: Void.self) { group in
                var waiting = ids.compactMap { items[$0] }.makeIterator()
                for _ in 0..<Self.parallelFetches {
                    if let item = waiting.next() { group.addTask { await self.fetch(item, in: store) } }
                }
                while await group.next() != nil {
                    if let item = waiting.next() { group.addTask { await self.fetch(item, in: store) } }
                }
            }
            // Opening the page again retries whatever failed.
            fetching[model.period] = nil
        }
    }

    private func fetch(_ item: Item, in store: YearStore) async {
        do {
            try Scanner.checkDisk(at: store.root)
            _ = try await video(item, in: store)
        } catch {
            FileHandle.standardError.write(Data("Video \(item.id): \(error.localizedDescription)\n".utf8))
        }
    }

    /// The playable copy of a video, made when it does not exist yet.
    private func video(_ item: Item, in store: YearStore) async throws -> URL {
        let file = store.media.appendingPathComponent("\(item.id).mp4")
        if !FileManager.default.fileExists(atPath: file.path) { try await export(item, to: file) }
        return file
    }

    private func export(_ item: Item, to file: URL) async throws {
        if let running = exports[file] { return try await running.value }
        let library = engine.library
        let task = Task {
            // Exported under another name first, so a half-written video is never served.
            let partial = file.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString).mp4")
            do {
                try await library.exportVideo(item.localId, to: partial)
                try FileManager.default.moveItem(at: partial, to: file)
            } catch {
                try? FileManager.default.removeItem(at: partial)
                throw error
            }
        }
        exports[file] = task
        defer { exports[file] = nil }
        try await task.value
    }

    private func check(_ period: Period) -> PrivacyCheck { PrivacyCheck(store: engine.store(period)) }

    private func review(_ period: Period) -> ReviewCommands {
        ReviewCommands(store: engine.store(period), lessons: engine.lessons)
    }

    private func period(_ request: HTTPRequest) throws -> Period {
        guard let period = request.query["period"].flatMap(Period.init) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "period"))
        }
        return period
    }

    private func bodyPeriod(_ request: HTTPRequest) throws -> Period {
        try JSON.decoder.decode(PeriodBody.self, from: request.body).period
    }
}
