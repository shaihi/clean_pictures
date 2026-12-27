import Foundation
import PhotoCullCore
import Vision

/// Scores previews and groups similar shots, using the PhotoCull components.
struct Analyzer: Sendable {
    struct Result: Sendable {
        let features: AssetFeatures
        let aesthetic: Double?
        let isUtility: Bool?
    }

    private let backend: AnalysisBackendBundle

    /// - Parameter previews: preview file by Photos identifier.
    init(previews: [String: URL]) {
        backend = AnalysisBackend.makeDefault { asset in
            guard let url = previews[asset.id] else { throw LibraryError.unavailable("a preview") }
            return try Data(contentsOf: url)
        }
    }

    func analyze(_ asset: PhotoAsset, preview: URL) async throws -> Result {
        let image = try await backend.preprocessor.preprocess(asset)
        let (aesthetic, isUtility) = Self.aesthetics(preview)
        return Result(
            features: AssetFeatures(
                assetId: asset.id,
                featureVector: try await backend.featureExtractor.extractFeatures(from: image),
                sharpnessScore: try await backend.sharpnessAnalyzer.analyzeSharpness(of: image),
                exposureScore: try ExposureScorer().score(asset: asset, image: image).value,
                subjectScore: try SubjectScorer().score(asset: asset, image: image).value),
            aesthetic: aesthetic, isUtility: isUtility)
    }

    /// Apple's own quality score (-1...1) and whether the picture is utilitarian, like a receipt.
    private static func aesthetics(_ url: URL) -> (Double?, Bool?) {
        let request = VNCalculateImageAestheticsScoresRequest()
        try? VNImageRequestHandler(url: url).perform([request])
        return (request.results?.first.map { Double($0.overallScore) }, request.results?.first?.isUtility)
    }
}

/// Groups of similar shots with the technically best one first.
struct SimilarityGrouper {
    /// Similar shots are looked for this far apart in time.
    static let timeWindowSeconds = 300.0
    static let similarityThreshold = 0.15

    static func groups(assets: [PhotoAsset], features: [String: AssetFeatures]) -> [[String]] {
        let configuration = CullConfiguration(
            enableNearDuplicates: true, enableBurstGrouping: true,
            nearDuplicateTimeWindowSeconds: timeWindowSeconds, similarityThreshold: similarityThreshold)
        let known = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0) })
        let candidates = MetadataPrefilter().candidates(from: assets, configuration: configuration)
        let pairs = SimilarityScorer().confirmPairs(candidates, features: features, threshold: similarityThreshold)
        return SimilarityGroupBuilder().buildGroups(from: pairs, assets: known).map { group in
            BestShotRanker()
                .rank(group: group, features: features, pairs: pairs, assets: known, configuration: configuration)
                .map(\.asset.id)
        }
    }
}
