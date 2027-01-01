import Foundation

/// The small part of HTTP/1.1 that the review page needs.
struct HTTPRequest {
    let method: String
    let path: String
    let query: [String: String]
    let headers: [String: String]
    let body: Data

    static let maximumBytes = 8_000_000

    enum Parsed { case incomplete, invalid, request(HTTPRequest) }

    static func parse(_ data: Data) -> Parsed {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > 64_000 ? .invalid : .incomplete
        }
        guard let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .invalid }
        let lines = head.components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        guard start.count == 3, let url = URLComponents(string: String(start[1])) else { return .invalid }
        let headers = Dictionary(lines.dropFirst().compactMap { line -> (String, String)? in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            return (line[..<colon].lowercased(), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }, uniquingKeysWith: { first, _ in first })
        let length = headers["content-length"].map { Int($0) ?? -1 } ?? 0
        guard (0...maximumBytes).contains(length) else { return .invalid }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        let query = Dictionary((url.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        return .request(HTTPRequest(method: String(start[0]), path: url.path, query: query, headers: headers,
                                    body: Data(body.prefix(length))))
    }
}

struct HTTPResponse {
    var status = 200
    var type = "application/json"
    var headers: [String: String] = [:]
    var body = Data()

    static func json(_ value: some Encodable) throws -> HTTPResponse {
        HTTPResponse(body: try JSON.encoder.encode(value))
    }

    static func error(_ status: Int, _ message: String) -> HTTPResponse {
        let body = (try? JSON.encoder.encode(["error": message])) ?? Data()
        return HTTPResponse(status: status, body: body)
    }

    /// A file, or the part of it that a `Range` header asks for. Video players need parts.
    static func file(_ url: URL, type: String, range: String?) throws -> HTTPResponse {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var response = HTTPResponse(type: type, headers: ["Accept-Ranges": "bytes", "Cache-Control": "private, max-age=3600"])
        guard let range, let part = bytes(of: range, size: data.count) else {
            response.body = data
            return response
        }
        response.status = 206
        response.headers["Content-Range"] = "bytes \(part.lowerBound)-\(part.upperBound - 1)/\(data.count)"
        response.body = data.subdata(in: part)
        return response
    }

    static func bytes(of header: String, size: Int) -> Range<Int>? {
        guard header.hasPrefix("bytes="), size > 0 else { return nil }
        let ends = header.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard ends.count == 2 else { return nil }
        switch (ends[0], ends[1]) {
        case (let start?, let end) where start < size && (end ?? start) >= start:
            // Limited before adding, because the header may name the largest number there is.
            return start..<min(end ?? size - 1, size - 1) + 1
        case (nil, let last?) where last > 0:
            return max(0, size - last)..<size
        default:
            return nil
        }
    }

    func serialized() -> Data {
        let reasons = [200: "OK", 206: "Partial Content", 400: "Bad Request", 403: "Forbidden", 404: "Not Found",
                       409: "Conflict", 500: "Internal Server Error"]
        let all = headers.merging([
            "Content-Type": type, "Content-Length": String(body.count), "Connection": "close",
            "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer",
        ]) { own, _ in own }
        let head = "HTTP/1.1 \(status) \(reasons[status] ?? "")\r\n"
            + all.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)\r\n" }.joined() + "\r\n"
        return Data(head.utf8) + body
    }
}
