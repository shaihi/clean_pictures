import CryptoKit
import Foundation

public enum UpdateError: LocalizedError, Equatable {
    case offline, notPublic, damaged, noArchive
    case refused(Int)
    case cannotReplace(String)
    case needsNewerSystem(String)

    public var errorDescription: String? {
        switch self {
        case .offline: "GitHub could not be reached. Check your internet connection and try again."
        case .notPublic: "The releases are not public. To update from here, install GitHub's program gh and sign in with access to the project."
        case .refused(let code): "GitHub did not answer (error \(code)). Try again later."
        case .damaged: "The download is not the app that was released, so nothing was changed. Try again later."
        case .noArchive: "The new version has no file to install. Download it from its page."
        case .needsNewerSystem(let version): "The new version needs macOS \(version) or later, so nothing was changed."
        case .cannotReplace(let reason): "The app could not be replaced. \(reason)"
        }
    }
}

/// Finds a newer version and puts it in place of the app.
public struct Updater: Sendable {
    let source: any ReleaseSource
    let current: AppVersion

    public init(source: any ReleaseSource = GitHubReleases(), current: AppVersion) {
        self.source = source; self.current = current
    }

    /// Nil when this is the newest version.
    public func newer() async throws -> Release? {
        let latest = try await source.latest()
        guard let version = latest.version, version > current else { return nil }
        return latest
    }

    /// The running app stays in memory until it quits, so it has to be started again afterwards.
    public func install(_ release: Release, over app: URL) async throws {
        try Self.checkPlace(of: app)
        guard let archive = release.archive, let version = release.version else { throw UpdateError.noArchive }
        let files = FileManager.default
        // On the same disk as the app, so that the swap happens at once.
        let folder: URL
        do { folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) }
        catch { throw UpdateError.cannotReplace(error.localizedDescription) }
        defer { try? files.removeItem(at: folder) }

        let zip = folder.appendingPathComponent("update.zip"), unpacked = folder.appendingPathComponent("unpacked")
        try await source.download(archive, of: release, to: zip)
        guard try archive.digest == "sha256:" + Self.checksum(of: zip) else { throw UpdateError.damaged }
        guard try await run("/usr/bin/ditto", "-x", "-k", zip.path, unpacked.path) else { throw UpdateError.damaged }
        let new = unpacked.appendingPathComponent("Clean Pictures.app")
        guard let info = Self.info(of: new), info.identifier == Self.info(of: app)?.identifier, info.version == version,
              try await run("/usr/bin/codesign", "--verify", "--deep", "--strict", new.path)
        else { throw UpdateError.damaged }
        if let needed = info.system, needed > Self.system { throw UpdateError.needsNewerSystem(needed.description) }
        try Task.checkCancellation()
        do { _ = try files.replaceItemAt(app, withItemAt: new) }
        catch { throw UpdateError.cannotReplace(error.localizedDescription) }
    }

    /// macOS runs an app from a random read-only place until the user has moved it.
    static func checkPlace(of app: URL) throws {
        let path = app.resolvingSymlinksInPath().path
        guard !path.contains("/AppTranslocation/"), !path.hasPrefix("/Volumes/") else {
            throw UpdateError.cannotReplace("Move Clean Pictures to the Applications folder first.")
        }
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw UpdateError.cannotReplace("You are not allowed to change the folder it is in.")
        }
    }

    private static var system: AppVersion {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return AppVersion("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")!
    }

    /// What the app says about itself, with the oldest macOS it runs on.
    private static func info(of app: URL) -> (identifier: String, version: AppVersion, system: AppVersion?)? {
        // Not with Bundle, which remembers what it read before.
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let identifier = list["CFBundleIdentifier"] as? String,
              let version = (list["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
        else { return nil }
        return (identifier, version, (list["LSMinimumSystemVersion"] as? String).flatMap(AppVersion.init))
    }

    private static func checksum(of file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }

    private func run(_ program: String, _ arguments: String...) async throws -> Bool {
        try await Subprocess(executable: URL(fileURLWithPath: program), arguments: arguments,
                             environment: ["PATH": "/usr/bin:/bin"], limit: 300).run().status == 0
    }
}
