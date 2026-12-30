import CoreGraphics
import Foundation

/// An item as the library reports it, before the scan gives it a number.
public struct SourceAsset: Sendable {
    public let localId: String
    public let date: Date
    public let kind: ItemKind
    public let width: Int
    public let height: Int
    public let duration: Double
    public let isFavorite: Bool
    public let isEdited: Bool
    public let isScreenshot: Bool
    public let isLive: Bool
    public let burstId: String?
    /// Frames in the burst this item stands for, counting those Photos hides.
    public var burstCount: Int? = nil
    public let albums: [String]
    /// When anything about it last changed, if the library tells.
    public var modified: Date? = nil
}

/// How many photos and videos there are, the way Photos counts them.
public struct ItemCount: Sendable, Equatable {
    public var photos: Int
    public var videos: Int
    public var total: Int { photos + videos }

    public init(photos: Int = 0, videos: Int = 0) { self.photos = photos; self.videos = videos }

    mutating func add(_ kind: ItemKind) {
        if kind == .video { videos += 1 } else { photos += 1 }
    }
}

public enum LibraryError: LocalizedError {
    case notAuthorized
    case unavailable(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .notAuthorized:
            "No access to Photos. Allow full access in System Settings > Privacy & Security > Photos."
        case .unavailable(let what): "Could not load \(what)."
        case .cancelled: "You cancelled the deletion. Nothing in that batch was deleted."
        }
    }
}

public protocol PhotoLibrary: Sendable {
    func authorize() async throws
    /// Number of visible items by month.
    func countsByMonth() async throws -> [Period: ItemCount]
    /// The items of a year or a month, oldest first.
    func assets(in period: Period) async throws -> [SourceAsset]
    /// A small image, taken from this Mac when possible and from iCloud otherwise.
    func preview(_ localId: String, maxPixels: Int) async throws -> CGImage
    func videoFrames(_ localId: String, count: Int, maxPixels: Int) async throws -> [CGImage]
    /// A playable copy of a video, written to `destination`.
    func exportVideo(_ localId: String, to destination: URL) async throws
    /// The names the files had when they were imported, for the items still in the library.
    func filenames(_ localIds: [String]) async throws -> [String: String]
    /// How many bytes the originals take, also those that are only in iCloud. Items without a known size are left out.
    func sizes(_ localIds: [String]) async throws -> [String: Int64]
    /// Which of these are in an album of the user.
    func inAlbums(_ localIds: [String]) async throws -> Set<String>
    func liveState(_ localIds: [String]) async throws -> [String: LiveState]
    /// Moves items to Recently Deleted. macOS asks the user to confirm.
    func delete(_ localIds: [String]) async throws
}
