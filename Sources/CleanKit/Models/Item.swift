import Foundation

public enum ItemKind: String, Codable, Sendable { case photo, video }

/// One photo or video of a year, as recorded by the scan. `id` is a small number that stays
/// stable across rescans; `localId` is the Photos identifier.
public struct Item: Codable, Sendable, Identifiable, Equatable {
    public let id: Int
    public let localId: String
    public let date: Date
    public let kind: ItemKind
    public let width: Int
    public let height: Int
    public let duration: Double
    public internal(set) var isFavorite: Bool
    public internal(set) var isEdited: Bool
    public let isScreenshot: Bool
    public let isLive: Bool
    public let burstId: String?
    /// Frames in the burst this item stands for, when there is more than one.
    public let burstCount: Int?
    public let albums: [String]
    public var hasPreview: Bool
    public var group: Int?
    public var isSharpestOfGroup: Bool
    public var sharpness: Double?
    public var aesthetic: Double?
    public var isUtility: Bool?

    /// What the user allows. Not saved with the item: the store fills it in.
    var candidates = Candidates.standard

    /// Never marked or deleted.
    public var isLocked: Bool {
        isFavorite && !candidates.favorites || isEdited && !candidates.edited || !albums.isEmpty && !candidates.albums
    }

    /// What sets the item apart, in words. An album counts only when it keeps the item.
    var distinction: String? {
        let words = [isFavorite ? "favorite" : nil, isEdited ? "edited" : nil,
                     !albums.isEmpty && !candidates.albums ? "in an album" : nil].compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case id, localId, date, kind, width, height, duration, isFavorite, isEdited, isScreenshot, isLive, burstId, burstCount
        case albums, hasPreview, group, isSharpestOfGroup, sharpness, aesthetic, isUtility
    }

    public init(
        id: Int, localId: String, date: Date, kind: ItemKind = .photo,
        width: Int = 0, height: Int = 0, duration: Double = 0,
        isFavorite: Bool = false, isEdited: Bool = false, isScreenshot: Bool = false,
        isLive: Bool = false, burstId: String? = nil, burstCount: Int? = nil, albums: [String] = [],
        hasPreview: Bool = true, group: Int? = nil, isSharpestOfGroup: Bool = false,
        sharpness: Double? = nil, aesthetic: Double? = nil, isUtility: Bool? = nil
    ) {
        self.id = id; self.localId = localId; self.date = date; self.kind = kind
        self.width = width; self.height = height; self.duration = duration
        self.isFavorite = isFavorite; self.isEdited = isEdited; self.isScreenshot = isScreenshot
        self.isLive = isLive; self.burstId = burstId; self.burstCount = burstCount.flatMap { $0 > 1 ? $0 : nil }
        self.albums = albums
        self.hasPreview = hasPreview; self.group = group; self.isSharpestOfGroup = isSharpestOfGroup
        self.sharpness = sharpness; self.aesthetic = aesthetic; self.isUtility = isUtility
    }
}

/// Everything scanned so far of one year, whether as a whole or month by month.
public struct YearScan: Codable, Sendable, Equatable {
    public let year: Int
    public let scannedAt: Date
    public let items: [Item]

    public init(year: Int, scannedAt: Date, items: [Item]) {
        self.year = year; self.scannedAt = scannedAt; self.items = items
    }
}
