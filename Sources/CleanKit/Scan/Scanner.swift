import CoreGraphics
import Foundation
import PhotoCullCore

public struct ScanProgress: Sendable, Equatable {
    public let step: String
    public let done: Int
    public let total: Int
}

public enum ScanError: LocalizedError {
    case lowDisk(freeGB: Double)
    public var errorDescription: String? {
        switch self {
        case .lowDisk(let free):
            String(format: "Stopped: only %.1f GB free. What is finished is kept, so trying again continues.", free)
        }
    }
}

/// Reads one year or month: saves previews, scores them and groups similar shots.
public struct Scanner: Sendable {
    public static let previewPixels = 1024
    static let minimumFreeBytes = 8_000_000_000
    private static let previewQuality = 0.7
    private static let parallelJobs = 4

    private let library: any PhotoLibrary
    private let store: YearStore

    public init(library: any PhotoLibrary, store: YearStore) {
        self.library = library; self.store = store
    }

    /// Returns the items of the period. What was scanned of the rest of the year stays as it is.
    @discardableResult
    public func run(progress: @escaping @Sendable (ScanProgress) -> Void) async throws -> [Item] {
        try store.prepare()
        progress(ScanProgress(step: "Reading library", done: 0, total: 0))
        let assets = try await library.assets(in: store.period)
        let before = try store.scan()?.items ?? []
        let known = Dictionary(before.map { ($0.localId, $0.id) }, uniquingKeysWith: { $1 })
        let numbers = Self.numbers(for: assets, known: known.merging(try store.numbers()) { $1 })
        try store.save(numbers: numbers)
        // Another month can have an unfinished scan too, which is kept.
        let started = try store.startedScan()
        let own = Dictionary(uniqueKeysWithValues: assets.map {
            (numbers[$0.localId]!, Calendar.current.component(.month, from: $0.date))
        })
        try store.save(startedScan: started.merging(own) { $1 })

        let readable = try await savePreviews(assets, numbers: numbers, progress: progress)
        let photoAssets = assets.filter { readable.contains($0.localId) }.map(Self.photoAsset)
        let previews = Dictionary(uniqueKeysWithValues: photoAssets.map { ($0.id, store.preview(numbers[$0.id]!)) })
        let results = try await analyze(photoAssets, previews: previews, progress: progress)

        progress(ScanProgress(step: "Grouping similar shots", done: 0, total: 0))
        let groups = SimilarityGrouper.groups(assets: photoAssets, features: results.mapValues(\.features))
        let others = Self.outside(store.period, items: before, scanned: Set(assets.map(\.localId)))
        let items = Self.items(assets, numbers: numbers, readable: readable, results: results, groups: groups,
                               firstGroup: (others.compactMap(\.group).max() ?? 0) + 1)
        try store.save(scan: YearScan(year: store.year, scannedAt: Date(),
                                      items: (others + items).sorted { ($0.date, $0.id) < ($1.date, $1.id) }))
        try store.save(startedScan: started.filter { store.period.month != nil && $0.value != store.period.month && own[$0.key] == nil })
        return items
    }

    // MARK: - Steps

    private func savePreviews(
        _ assets: [SourceAsset], numbers: [String: Int], progress: @escaping @Sendable (ScanProgress) -> Void
    ) async throws -> Set<String> {
        let saved = try await concurrently(assets, step: "Saving previews", progress: progress) { asset in
            try await savePreview(asset, number: numbers[asset.localId]!) ? asset.localId : nil
        }
        return Set(saved.compactMap { $0 })
    }

    /// Returns false when the item could not be read; the scan goes on without it.
    private func savePreview(_ asset: SourceAsset, number: Int) async throws -> Bool {
        let preview = store.preview(number)
        if FileManager.default.fileExists(atPath: preview.path) { return true }
        try Self.checkDisk(at: store.root)
        do {
            if asset.kind == .video {
                let frames = try await library.videoFrames(asset.localId, count: 4, maxPixels: Self.previewPixels / 2)
                if let sheet = SheetRenderer.frameGrid(frames) {
                    try ImageFile.save(sheet, to: store.framesSheet(number), quality: Self.previewQuality)
                }
            }
            let image = try await library.preview(asset.localId, maxPixels: Self.previewPixels)
            try ImageFile.save(image, to: preview, quality: Self.previewQuality)
            return true
        } catch {
            // Stopping says nothing about the item.
            try Task.checkCancellation()
            FileHandle.standardError.write(Data("Item \(number): \(error.localizedDescription)\n".utf8))
            return false
        }
    }

    private func analyze(
        _ assets: [PhotoAsset], previews: [String: URL], progress: @escaping @Sendable (ScanProgress) -> Void
    ) async throws -> [String: Analyzer.Result] {
        let analyzer = Analyzer(previews: previews)
        let results = try await concurrently(assets, step: "Comparing shots", progress: progress) { asset in
            (asset.id, try? await analyzer.analyze(asset, preview: previews[asset.id]!))
        }
        return Dictionary(uniqueKeysWithValues: results.compactMap { id, result in result.map { (id, $0) } })
    }

    private func concurrently<Input: Sendable, Output: Sendable>(
        _ inputs: [Input], step: String, progress: @escaping @Sendable (ScanProgress) -> Void,
        work: @escaping @Sendable (Input) async throws -> Output
    ) async throws -> [Output] {
        try await withThrowingTaskGroup(of: Output.self) { group in
            var waiting = inputs.makeIterator()
            for _ in 0..<Self.parallelJobs {
                if let input = waiting.next() { group.addTask(executorPreference: BlockingExecutor.shared) { try await work(input) } }
            }
            var outputs: [Output] = []
            while let output = try await group.next() {
                outputs.append(output)
                progress(ScanProgress(step: step, done: outputs.count, total: inputs.count))
                if let input = waiting.next() { group.addTask(executorPreference: BlockingExecutor.shared) { try await work(input) } }
            }
            return outputs
        }
    }

    // MARK: - Pure helpers

    /// Keeps the number of every item seen before, so existing marks stay valid after a rescan.
    static func numbers(for assets: [SourceAsset], known: [String: Int]) -> [String: Int] {
        let new = assets.map(\.localId).filter { known[$0] == nil }
        let first = (known.values.max() ?? 0) + 1
        return known.merging(zip(new, first...)) { old, _ in old }
    }

    /// Items of the year that scanning `period` does not replace.
    static func outside(_ period: Period, items: [Item], scanned: Set<String>) -> [Item] {
        guard let month = period.month else { return [] }
        return items.filter {
            Calendar.current.component(.month, from: $0.date) != month && !scanned.contains($0.localId)
        }
    }

    static func items(
        _ assets: [SourceAsset], numbers: [String: Int], readable: Set<String>,
        results: [String: Analyzer.Result], groups: [[String]], firstGroup: Int = 1
    ) -> [Item] {
        let groupOf = Dictionary(uniqueKeysWithValues: groups.enumerated().flatMap { index, ids in
            ids.map { ($0, index + firstGroup) }
        })
        let best = Set(groups.compactMap(\.first))
        return assets.map { asset in
            let result = results[asset.localId]
            return Item(
                id: numbers[asset.localId]!, localId: asset.localId, date: asset.date, kind: asset.kind,
                width: asset.width, height: asset.height, duration: asset.duration,
                isFavorite: asset.isFavorite, isEdited: asset.isEdited, isScreenshot: asset.isScreenshot,
                isLive: asset.isLive, burstId: asset.burstId, burstCount: asset.burstCount, albums: asset.albums,
                hasPreview: readable.contains(asset.localId), group: groupOf[asset.localId],
                isSharpestOfGroup: best.contains(asset.localId),
                sharpness: result?.features.sharpnessScore.value, aesthetic: result?.aesthetic,
                isUtility: result?.isUtility)
        }
    }

    private static func photoAsset(_ asset: SourceAsset) -> PhotoAsset {
        PhotoAsset(id: asset.localId, creationDate: asset.date, pixelWidth: asset.width, pixelHeight: asset.height,
                   isFavorite: asset.isFavorite, isEdited: asset.isEdited, burstIdentifier: asset.burstId,
                   mediaType: asset.kind == .video ? .video : .image)
    }

    static func checkDisk(at url: URL) throws {
        let values = try url.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        guard let free = values.volumeAvailableCapacity, free < minimumFreeBytes else { return }
        throw ScanError.lowDisk(freeGB: Double(free) / 1e9)
    }
}
