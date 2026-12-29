import Foundation
import Vision

/// Tells whether a picture could get the user's account blocked: someone naked or in underwear, on a toilet,
/// breastfeeding, something sexual, or a wound. Swimwear, bare chests and empty bathrooms are fine.
///
/// Measured on 151 family photos that an earlier, wider rule called private (swimwear and bare chests included) and 110
/// of the 1,431 others: the model and the labels together hid 85 and 1. The model alone hid 79, among them all 22 that
/// the wider rule called naked. The labels alone, which older versions of macOS use, hid 40 of the 151, and 2 of the
/// 1,431 others.
public enum PrivatePicture {
    /// They tell where someone is, not whether that person is dressed, but they find a few baths that the model misses.
    private static let labels: Set<String> = ["bath", "shower", "toilet_seat", "diaper"]
    /// Low on purpose: hiding too much costs a click, hiding too little cannot be undone.
    private static let labelConfidence: Float = 0.05

    /// False when only the labels can be used, which find less.
    public static var usesModel: Bool { SystemModel.isAvailable }

    public static func look(at pictures: [URL], usesModel: Bool = usesModel) async throws -> PrivacyRecord.Finding {
        try await look(at: pictures, usesModel: usesModel, asksModel: SystemModel.findsPrivate, hasLabel: hasPrivateLabel)
    }

    static func look(at pictures: [URL], usesModel: Bool, asksModel: (URL) async throws -> Bool,
                     hasLabel: (URL) -> Bool) async throws -> PrivacyRecord.Finding {
        // First, because they take no time.
        if pictures.contains(where: hasLabel) { return .item }
        guard usesModel else { return .ordinary }
        for picture in pictures where try await asksModel(picture) { return .item }
        return .ordinary
    }

    /// A picture that cannot be examined counts as private.
    static func hasPrivateLabel(_ picture: URL) -> Bool {
        let request = VNClassifyImageRequest()
        guard (try? VNImageRequestHandler(url: picture).perform([request])) != nil, let results = request.results else { return true }
        return results.contains { labels.contains($0.identifier) && $0.confidence > labelConfidence }
    }
}
