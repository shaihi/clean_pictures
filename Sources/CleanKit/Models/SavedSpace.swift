import Foundation

/// How much room deleted items took in the library. The movie of a Live Photo counts as a part of the photo.
public struct SavedSpace: Codable, Sendable, Equatable {
    public let photos: Int64
    public let videos: Int64
    /// Deleted items of which the size was not recorded, such as those deleted with version 1.1.0 or earlier.
    public let unmeasured: Int
    /// Some of the sizes are estimates.
    public let isEstimate: Bool

    public var total: Int64 { photos + videos }

    public init(photos: Int64 = 0, videos: Int64 = 0, unmeasured: Int = 0, isEstimate: Bool = false) {
        self.photos = photos; self.videos = videos; self.unmeasured = unmeasured; self.isEstimate = isEstimate
    }

    init(_ records: [DeletionRecord]) {
        func bytes(_ kind: ItemKind) -> Int64 { records.filter { $0.kind == kind }.compactMap(\.bytes).reduce(0, +) }
        self.init(photos: bytes(.photo), videos: bytes(.video),
                  unmeasured: records.filter { $0.kind == nil || $0.bytes == nil }.count,
                  isEstimate: records.contains { $0.isEstimate == true })
    }

    public static func + (one: SavedSpace, other: SavedSpace) -> SavedSpace {
        SavedSpace(photos: one.photos + other.photos, videos: one.videos + other.videos,
                   unmeasured: one.unmeasured + other.unmeasured, isEstimate: one.isEstimate || other.isEstimate)
    }

    /// "5 GB saved (photos 2 GB, videos 3 GB)", or nil when no size is known.
    public var text: String? {
        guard total > 0 else { return nil }
        let parts = [("photos", photos), ("videos", videos)].filter { $0.1 > 0 }.map { "\($0.0) \(Self.size($0.1))" }
        return "\(unmeasured > 0 ? "at least " : isEstimate ? "about " : "")\(Self.size(total)) saved (\(parts.joined(separator: ", ")))"
    }

    private static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
}
