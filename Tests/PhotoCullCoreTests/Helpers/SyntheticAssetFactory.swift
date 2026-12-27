import Foundation
@testable import PhotoCullCore

enum SyntheticAssetFactory {
    static func asset(
        id: String = UUID().uuidString,
        creationDate: Date? = nil,
        isFavorite: Bool = false,
        isEdited: Bool = false
    ) -> PhotoAsset {
        PhotoAsset(id: id, creationDate: creationDate, isFavorite: isFavorite, isEdited: isEdited)
    }
}
