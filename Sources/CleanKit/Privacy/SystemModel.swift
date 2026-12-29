import Foundation
#if canImport(FoundationModels) && compiler(>=6.4)
import FoundationModels
#endif

public enum SystemModelError: LocalizedError {
    case stopped
    public var errorDescription: String? {
        "The model of macOS that looks for private photos is no longer available. Nothing was sent. Check Apple Intelligence in System Settings, then press Filter again."
    }
}

/// The language model that is part of macOS 27. It runs on this Mac; the variant on Apple's servers is another class.
enum SystemModel {
    /// The words that hide a picture. The others in the question only give the model somewhere else to put it: without
    /// them it calls swimwear and bare chests naked more often.
    static let words = ["NAKED", "UNDERWEAR", "TOILET", "BREASTFEEDING", "SEXUAL", "WOUND"]
    private static let harmless = ["SWIMWEAR", "SHIRTLESS", "NONE"]
    private static let pixels = 768
    private static let question = """
    Sort this family photo for a privacy filter. Answer with every word of this list that applies, separated by commas, and nothing else:
    NAKED (a person or baby without clothes, also in a bath or shower)
    UNDERWEAR (a person in only underwear or only a diaper)
    TOILET (a person who sits on a toilet or potty)
    BREASTFEEDING
    SEXUAL (sexual acts or poses)
    WOUND (an open wound or a lot of blood)
    SWIMWEAR (a person in a swimsuit or swim shorts)
    SHIRTLESS (a person without a shirt who wears trousers or shorts)
    NONE (everyone is dressed, or there are no people)
    """

    static func isPrivate(answer: String) -> Bool {
        let said = Set(answer.uppercased().components(separatedBy: CharacterSet.letters.inverted))
        // An answer without any word of the list is not a reason to send the picture.
        return !said.isDisjoint(with: words) || said.isDisjoint(with: harmless)
    }

    #if canImport(FoundationModels) && compiler(>=6.4)
    static var isAvailable: Bool {
        guard #available(macOS 27.0, *) else { return false }
        return model.isAvailable
    }

    @available(macOS 27.0, *)
    private static var model: SystemLanguageModel { SystemLanguageModel(guardrails: .permissiveContentTransformations) }

    static func findsPrivate(in picture: URL) async throws -> Bool {
        guard #available(macOS 27.0, *) else { throw SystemModelError.stopped }
        guard let image = ImageFile.load(picture, maxPixels: pixels) else { return true }
        do {
            let answer = try await LanguageModelSession(model: model)
                .respond(options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 40)) { question; Attachment(image) }
            return isPrivate(answer: answer.content)
        } catch {
            try Task.checkCancellation()
            guard model.isAvailable else { throw SystemModelError.stopped }
            // Refusing to look is an answer too, and any other failure must not let a picture through.
            return true
        }
    }
    #else
    static let isAvailable = false
    static func findsPrivate(in picture: URL) async throws -> Bool { throw SystemModelError.stopped }
    #endif
}
