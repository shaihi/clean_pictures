import AVFoundation
import Foundation
import ImageIO

/// A folder of image and video files standing in for Photos, for tests and trial runs.
/// Its `delete` only remembers identifiers; it never removes a file.
public actor FolderLibrary: PhotoLibrary {
    private let folder: URL
    private var deleted: Set<String> = []

    public init(folder: URL) { self.folder = folder }

    public func authorize() {}

    public func countsByMonth() throws -> [Period: ItemCount] {
        try allAssets().reduce(into: [:]) { $0[Period(monthOf: $1.date), default: ItemCount()].add($1.kind) }
    }

    public func assets(in period: Period) throws -> [SourceAsset] {
        try allAssets().filter {
            let month = Period(monthOf: $0.date)
            return month == period || month.wholeYear == period
        }
    }

    public func preview(_ localId: String, maxPixels: Int) async throws -> CGImage {
        if ["mov", "mp4"].contains(url(localId).pathExtension.lowercased()) {
            guard let frame = try await videoFrames(localId, count: 1, maxPixels: maxPixels).first
            else { throw LibraryError.unavailable(localId) }
            return frame
        }
        guard let image = ImageFile.load(url(localId), maxPixels: maxPixels)
        else { throw LibraryError.unavailable(localId) }
        return image
    }

    public func videoFrames(_ localId: String, count: Int, maxPixels: Int) async throws -> [CGImage] {
        let video = AVURLAsset(url: url(localId))
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        let duration = try await video.load(.duration).seconds
        var frames: [CGImage] = []
        for index in 0..<count {
            let seconds = duration * (Double(index) + 0.5) / Double(count)
            frames.append(try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
        }
        return frames
    }

    public func exportVideo(_ localId: String, to destination: URL) throws {
        try FileManager.default.copyItem(at: url(localId), to: destination)
    }

    public func filenames(_ localIds: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: localIds.filter { !deleted.contains($0) }.map { ($0, url($0).lastPathComponent) })
    }

    public func sizes(_ localIds: [String]) -> [String: Int64] {
        Dictionary(uniqueKeysWithValues: localIds.compactMap { id in
            (try? url(id).resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }.map { (id, Int64($0)) }
        })
    }

    /// The folder counts as an album.
    public func inAlbums(_ localIds: [String]) -> Set<String> { Set(localIds) }

    public func liveState(_ localIds: [String]) -> [String: LiveState] {
        Dictionary(uniqueKeysWithValues: localIds.filter { !deleted.contains($0) }.map { ($0, LiveState()) })
    }

    public func delete(_ localIds: [String]) { deleted.formUnion(localIds) }

    private func url(_ localId: String) -> URL { folder.appendingPathComponent(localId) }

    private func allAssets() throws -> [SourceAsset] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            .filter { !deleted.contains($0) }
            .compactMap { name in
                let kind: ItemKind? = switch url(name).pathExtension.lowercased() {
                case "jpg", "jpeg", "png", "heic": .photo
                case "mov", "mp4": .video
                default: nil
                }
                guard let kind else { return nil }
                let (width, height, date) = ImageFile.properties(url(name))
                return SourceAsset(
                    localId: name, date: date, kind: kind, width: width, height: height,
                    duration: 0, isFavorite: false, isEdited: false, isScreenshot: false,
                    isLive: false, burstId: nil, albums: [folder.lastPathComponent])
            }
            .sorted { $0.date < $1.date }
    }
}
