import Foundation

/// Which special items may be suggested for deletion. The others always stay.
/// In a file next to the years, because filters run in processes of their own.
public struct Candidates: Codable, Sendable, Equatable {
    public var favorites: Bool
    public var edited: Bool
    public var albums: Bool

    public static let standard = Candidates()
    static let none = Candidates(favorites: false, edited: false, albums: false)

    public init(favorites: Bool = false, edited: Bool = false, albums: Bool = true) {
        self.favorites = favorites; self.edited = edited; self.albums = albums
    }

    private static func file(in dataDirectory: URL) -> URL { dataDirectory.appendingPathComponent("candidates.json") }

    public static func saved(in dataDirectory: URL) throws -> Candidates {
        let url = file(in: dataDirectory)
        guard FileManager.default.fileExists(atPath: url.path) else { return .standard }
        return try JSON.decoder.decode(Candidates.self, from: Data(contentsOf: url))
    }

    public func save(in dataDirectory: URL) throws {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        try JSON.encoder.encode(self).write(to: Self.file(in: dataDirectory), options: .atomic)
    }
}
