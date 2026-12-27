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
    public let isFavorite: Bool
    public let isEdited: Bool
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

    /// Favorites and edited items are never marked or deleted.
    public var isLocked: Bool { isFavorite || isEdited }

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
