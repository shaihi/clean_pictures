import Foundation

/// Where new versions come from.
public protocol ReleaseSource: Sendable {
    func latest() async throws -> Release
    func download(_ asset: Release.Asset, of release: Release, to file: URL) async throws
}

/// The releases on GitHub. Nothing about the user is sent. While the project is private GitHub answers "not found";
/// then GitHub's own program `gh` is asked, if the user has it and is signed in there.
public struct GitHubReleases: ReleaseSource {
    static let repository = "shaihi/clean_pictures"
    let session: URLSession
    let program: URL?

    public init() {
        let places = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", NSHomeDirectory() + "/.local/bin/gh"]
        self.init(session: .shared, program: places.first(where: FileManager.default.isExecutableFile).map { URL(fileURLWithPath: $0) })
    }

    init(session: URLSession, program: URL?) { self.session = session; self.program = program }

    public func latest() async throws -> Release {
        let path = "repos/\(Self.repository)/releases/latest"
        var request = URLRequest(url: URL(string: "https://api.github.com/\(path)")!, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await connect { try await session.data(for: request) }
        if try isFound(response) { return try JSONDecoder().decode(Release.self, from: data) }
        return try JSONDecoder().decode(Release.self, from: Data(try await ask(["api", path], limit: 60).utf8))
    }

    public func download(_ asset: Release.Asset, of release: Release, to file: URL) async throws {
        let (saved, response) = try await connect { try await session.download(from: asset.address) }
        defer { try? FileManager.default.removeItem(at: saved) }
        if try isFound(response) { return try FileManager.default.moveItem(at: saved, to: file) }
        _ = try await ask(["release", "download", release.tag, "--repo", Self.repository, "--pattern", asset.name, "--output", file.path],
                          limit: 1800)
    }

    private func connect<Answer>(_ work: () async throws -> Answer) async throws -> Answer {
        do { return try await work() } catch is URLError { throw UpdateError.offline }
    }

    /// False when it is not there, or not for everyone.
    private func isFound(_ response: URLResponse) throws -> Bool {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return false }
        guard code == 200 else { throw UpdateError.refused(code) }
        return true
    }

    private func ask(_ arguments: [String], limit: TimeInterval) async throws -> String {
        guard let program else { throw UpdateError.notPublic }
        let environment = ProcessInfo.processInfo.environment.merging(["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1"]) { $1 }
        let answer = try await Subprocess(executable: program, arguments: arguments, environment: environment, limit: limit,
                                          keepsInputOpen: false).run()
        guard answer.status == 0 else { throw UpdateError.notPublic }
        return answer.output
    }
}
