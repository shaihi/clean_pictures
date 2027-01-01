import Foundation

/// For text of a model, of a program or of an album, which can be anything.
extension String {
    /// Safe to print: nothing in it can control Terminal. Line breaks stay.
    var withoutControlCharacters: String {
        var clean = String.UnicodeScalarView()
        for scalar in unicodeScalars {
            clean.append(scalar == "\n" || !scalar.isControl ? scalar : " ")
        }
        return String(clean)
    }

    /// On one line, without control characters, and not longer than `limit` and the sign that it was cut.
    func oneLine(upTo limit: Int) -> String {
        let line = withoutControlCharacters.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        // Counted in scalars, because any number of accents can make up one character.
        let scalars = line.unicodeScalars
        return scalars.count > limit ? String(String.UnicodeScalarView(scalars.prefix(limit))) + "…" : line
    }
}

private extension Unicode.Scalar {
    /// Not the two invisible joiners, which emoji and some languages are written with.
    var isControl: Bool { CharacterSet.controlCharacters.contains(self) && !(0x200C...0x200D).contains(value) }
}
