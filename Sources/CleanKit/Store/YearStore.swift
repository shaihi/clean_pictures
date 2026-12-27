import Foundation

/// Files of one year: `data/<year>/`. JSON records stay; previews are removed when the year is done.
public struct YearStore: Sendable {
    public let year: Int
    public let root: URL

    public init(dataDirectory: URL, year: Int) {
        self.year = year
        self.root = dataDirectory.appendingPathComponent(String(year), isDirectory: true)
    }

    public var previews: URL { root.appendingPathComponent("previews", isDirectory: true) }
    public var frames: URL { root.appendingPathComponent("frames", isDirectory: true) }
    public var sheets: URL { root.appendingPathComponent("sheets", isDirectory: true) }
    public var media: URL { root.appendingPathComponent("media", isDirectory: true) }

    public func preview(_ id: Int) -> URL { previews.appendingPathComponent("\(id).jpg") }
    public func framesSheet(_ id: Int) -> URL { frames.appendingPathComponent("\(id).jpg") }

    public func prepare() throws {
        for directory in [previews, frames, sheets, media] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    public func scan() throws -> YearScan? { try load("scan.json") }
    public func save(scan: YearScan) throws { try write(scan, "scan.json") }

    /// The number of every item ever seen, by Photos identifier. Numbers are never reused, so a
    /// new photo can never inherit the preview or the mark of a deleted one.
    public func numbers() throws -> [String: Int] { try load("numbers.json") ?? [:] }
    public func save(numbers: [String: Int]) throws { try write(numbers, "numbers.json") }

    public func marks() throws -> [Mark] { try load("marks.json") ?? [] }
    public func save(marks: [Mark]) throws { try write(marks, "marks.json") }

    public func pendingBatch() throws -> [Int]? { try load("pending.json") }
    public func save(pendingBatch: [Int]) throws { try write(pendingBatch, "pending.json") }
    public func clearPendingBatch() { try? FileManager.default.removeItem(at: file("pending.json")) }

    public func decisions() throws -> [Decision] { try load("decisions.json") ?? [] }
    public func save(decisions: [Decision]) throws { try write(decisions, "decisions.json") }

    public func approval() throws -> Approval? { try load("approved.json") }
    public func save(approval: Approval) throws { try write(approval, "approved.json") }

    /// Called whenever a choice changes, so only an approval of the current choices can be used.
    public func removeApproval() throws {
        let url = file("approved.json")
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    public func deletions() throws -> [DeletionRecord] { try load("deleted.json") ?? [] }
    public func append(deletions new: [DeletionRecord]) throws {
        try write(try deletions() + new, "deleted.json")
    }

    /// Removes the images but keeps every record.
    public func removeImages() throws {
        for directory in [previews, frames, sheets, media]
        where FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    // MARK: - Private

    private func file(_ name: String) -> URL { root.appendingPathComponent(name) }

    private func load<T: Decodable>(_ name: String) throws -> T? {
        let url = file(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSON.decoder.decode(T.self, from: Data(contentsOf: url))
    }

    private func write<T: Encodable>(_ value: T, _ name: String) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSON.encoder.encode(value).write(to: file(name), options: .atomic)
    }
}

public enum JSON {
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
