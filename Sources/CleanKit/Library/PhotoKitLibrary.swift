import AVFoundation
import AppKit
import Photos

/// The real Photos library.
public final class PhotoKitLibrary: PhotoLibrary {
    /// A local image this large is good enough; anything smaller is fetched from iCloud.
    private static let acceptableLocalPixels = 500

    public init() {}

    public func authorize() async throws {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let status = current == .notDetermined
            ? await PHPhotoLibrary.requestAuthorization(for: .readWrite) : current
        guard status == .authorized else { throw LibraryError.notAuthorized }
    }

    public func countsByMonth() async throws -> [Period: ItemCount] {
        try await authorize()
        let calendar = Calendar.current
        var counts: [Period: ItemCount] = [:]
        PHAsset.fetchAssets(with: nil).enumerateObjects { asset, _, _ in
            guard Self.isReviewable(asset), let date = asset.creationDate else { return }
            counts[Period(monthOf: date, calendar: calendar), default: ItemCount()].add(asset.mediaType == .video ? .video : .photo)
        }
        return counts
    }

    public func assets(in period: Period) async throws -> [SourceAsset] {
        try await authorize()
        guard let interval = period.interval else { return [] }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@",
                                        interval.start as NSDate, interval.end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let albums = Self.albumNames(from: interval)
        var assets: [SourceAsset] = []
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            guard Self.isReviewable(asset), let date = asset.creationDate else { return }
            assets.append(SourceAsset(
                localId: asset.localIdentifier, date: date,
                kind: asset.mediaType == .video ? .video : .photo,
                width: asset.pixelWidth, height: asset.pixelHeight, duration: asset.duration,
                isFavorite: asset.isFavorite, isEdited: asset.hasAdjustments,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isLive: asset.mediaSubtypes.contains(.photoLive),
                burstId: asset.burstIdentifier,
                burstCount: asset.burstIdentifier.map(Self.burstCount), albums: albums[asset.localIdentifier] ?? [],
                modified: asset.modificationDate))
        }
        return assets
    }

    public func preview(_ localId: String, maxPixels: Int) async throws -> CGImage {
        let asset = try Self.asset(localId)
        if let local = await Self.image(asset, maxPixels: maxPixels, mode: .highQualityFormat, network: false) {
            return local
        }
        if let local = await Self.image(asset, maxPixels: maxPixels, mode: .fastFormat, network: false),
           max(local.width, local.height) >= min(Self.acceptableLocalPixels, maxPixels) {
            return local
        }
        guard let remote = await Self.image(asset, maxPixels: maxPixels, mode: .highQualityFormat, network: true)
        else { throw LibraryError.unavailable("the image") }
        return remote
    }

    public func videoFrames(_ localId: String, count: Int, maxPixels: Int) async throws -> [CGImage] {
        let video = try await Self.avAsset(try Self.asset(localId))
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
        let duration = try await video.load(.duration).seconds
        var frames: [CGImage] = []
        for index in 0..<count {
            let time = CMTime(seconds: duration * (Double(index) + 0.5) / Double(count), preferredTimescale: 600)
            if let frame = try? await generator.image(at: time).image { frames.append(frame) }
        }
        return frames
    }

    public func exportVideo(_ localId: String, to destination: URL) async throws {
        let video = try await Self.avAsset(try Self.asset(localId))
        guard let session = AVAssetExportSession(asset: video, presetName: AVAssetExportPresetMediumQuality)
        else { throw LibraryError.unavailable("the video") }
        try await session.export(to: destination, as: .mp4)
    }

    public func filenames(_ localIds: [String]) async throws -> [String: String] {
        try await authorize()
        var names: [String: String] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: localIds, options: nil).enumerateObjects { asset, _, _ in
            let resources = PHAssetResource.assetResources(for: asset)
            // A Live Photo also has a video resource, so the main one is picked by type.
            let main = resources.first { $0.type == (asset.mediaType == .video ? .video : .photo) } ?? resources.first
            names[asset.localIdentifier] = main?.originalFilename
        }
        return names
    }

    public func sizes(_ localIds: [String]) async throws -> [String: Int64] {
        try await authorize()
        var sizes: [String: Int64] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: localIds, options: nil).enumerateObjects { asset, _, _ in
            let known = PHAssetResource.assetResources(for: asset).compactMap(Self.size)
            if !known.isEmpty { sizes[asset.localIdentifier] = known.reduce(0, +) }
        }
        return sizes
    }

    public func inAlbums(_ localIds: [String]) async throws -> Set<String> {
        try await authorize()
        var found: Set<String> = []
        PHAsset.fetchAssets(withLocalIdentifiers: localIds, options: nil).enumerateObjects { asset, _, _ in
            PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil).enumerateObjects { album, _, stop in
                // The same albums that a scan reads.
                guard album.assetCollectionSubtype == .albumRegular else { return }
                found.insert(asset.localIdentifier)
                stop.pointee = true
            }
        }
        return found
    }

    public func liveState(_ localIds: [String]) async throws -> [String: LiveState] {
        try await authorize()
        var states: [String: LiveState] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: localIds, options: nil).enumerateObjects { asset, _, _ in
            states[asset.localIdentifier] = LiveState(isFavorite: asset.isFavorite, isEdited: asset.hasAdjustments, modified: asset.modificationDate)
        }
        return states
    }

    public func delete(_ localIds: [String]) async throws {
        try await authorize()
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: localIds, options: nil)
        guard assets.count > 0 else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
        } catch let error as PHPhotosError where error.code == .userCancelled {
            throw LibraryError.cancelled
        }
    }

    // MARK: - Private

    /// PhotoKit has the size but no public property for it, so it may be gone in a later macOS.
    private static func size(of resource: PHAssetResource) -> Int64? {
        guard resource.responds(to: NSSelectorFromString("fileSize")) else { return nil }
        return (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value
    }

    private static func isReviewable(_ asset: PHAsset) -> Bool {
        !asset.isHidden && (asset.mediaType == .image || asset.mediaType == .video)
    }

    private static func burstCount(_ identifier: String) -> Int {
        let options = PHFetchOptions()
        options.includeAllBurstAssets = true
        return PHAsset.fetchAssets(withBurstIdentifier: identifier, options: options).count
    }

    /// Names of the user's own albums for every asset of the interval.
    private static func albumNames(from interval: DateInterval) -> [String: [String]] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@",
                                        interval.start as NSDate, interval.end as NSDate)
        var names: [String: [String]] = [:]
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            .enumerateObjects { album, _, _ in
                guard let title = album.localizedTitle else { return }
                PHAsset.fetchAssets(in: album, options: options).enumerateObjects { asset, _, _ in
                    names[asset.localIdentifier, default: []].append(title)
                }
            }
        return names
    }

    private static func asset(_ localId: String) throws -> PHAsset {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil).firstObject
        else { throw LibraryError.unavailable("an item that is no longer in the library") }
        return asset
    }

    private static func image(
        _ asset: PHAsset, maxPixels: Int, mode: PHImageRequestOptionsDeliveryMode, network: Bool
    ) async -> CGImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = mode
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = network
        return await withCheckedContinuation { continuation in
            // Both delivery modes used here call back exactly once.
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: maxPixels, height: maxPixels),
                contentMode: .aspectFit, options: options
            ) { image, _ in
                continuation.resume(returning: image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            }
        }
    }

    private static func avAsset(_ asset: PHAsset) async throws -> AVAsset {
        let options = PHVideoRequestOptions()
        options.deliveryMode = .fastFormat
        options.isNetworkAccessAllowed = true
        return try await withCheckedThrowingContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, info in
                if let video {
                    continuation.resume(returning: video)
                } else {
                    continuation.resume(throwing: info?[PHImageErrorKey] as? Error
                                        ?? LibraryError.unavailable("the video"))
                }
            }
        }
    }
}
