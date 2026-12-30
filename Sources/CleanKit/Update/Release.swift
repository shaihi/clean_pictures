import Foundation

/// A version number such as 1.2.0, which compares by number: 1.10 is later than 1.9.
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    private let parts: [Int]
    public let description: String

    /// Nil for anything but numbers with dots, with or without a "v" in front.
    public init?(_ text: String) {
        let number = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
            .map { $0.allSatisfy { ("0"..."9").contains($0) } ? Int($0) : nil }
        guard !parts.contains(nil) else { return nil }
        self.parts = parts.compactMap { $0 }
        description = number
    }

    private func part(_ index: Int) -> Int { index < parts.count ? parts[index] : 0 }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        for index in 0..<max(a.parts.count, b.parts.count) where a.part(index) != b.part(index) {
            return a.part(index) < b.part(index)
        }
        return false
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
}

/// A release as GitHub describes it.
public struct Release: Decodable, Equatable, Sendable {
    public struct Asset: Decodable, Equatable, Sendable {
        public let name: String
        /// "sha256:" and the checksum that GitHub worked out when the file was uploaded.
        public let digest: String?
        public let address: URL
        enum CodingKeys: String, CodingKey { case name, digest, address = "browser_download_url" }
    }

    public let tag: String
    public let page: URL
    public let assets: [Asset]
    enum CodingKeys: String, CodingKey { case tag = "tag_name", page = "html_url", assets }

    public var version: AppVersion? { AppVersion(tag) }
    /// The app as a zip file.
    var archive: Asset? { version.flatMap { version in assets.first { $0.name == "Clean-Pictures-\(version).zip" } } }
}
