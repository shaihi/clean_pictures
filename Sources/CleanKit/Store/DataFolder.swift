import Foundation

/// Keeps other users of this Mac out of the data, which holds previews, also of private photos.
enum DataFolder {
    private static let ownerOnly = [FileAttributeKey.posixPermissions: 0o700]
    /// What the app writes into its data folder, besides a folder for every year.
    private static let files = ["server.json", "lessons.json", "candidates.json"]

    /// Makes the folder for this user only. One that exists is left as it is.
    static func create(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: ownerOnly)
    }

    /// Makes the data folder, or closes one that an earlier version made. `CLEAN_DATA` or a link may lead to a
    /// folder of the user's own, which keeps its permissions. The app's is recognized by its name, `data`, and by
    /// holding records of the app and nothing else. The folder of a year is recognized by its records.
    static func protect(_ dataDirectory: URL) throws {
        guard FileManager.default.fileExists(atPath: dataDirectory.path) else { return try create(dataDirectory) }
        let folder = dataDirectory.resolvingSymlinksInPath()
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") }
        let years = names.filter { isYear($0, in: folder) }
        for year in years { close(folder.appendingPathComponent(year).resolvingSymlinksInPath()) }
        let isOwn = names.allSatisfy { name in
            years.contains(name) || files.contains(name) || (name.hasPrefix("filter-") && name.hasSuffix(".command"))
        }
        if folder.lastPathComponent == "data", isOwn, !years.isEmpty || names.contains("server.json") { close(folder) }
    }

    private static func isYear(_ name: String, in folder: URL) -> Bool {
        Int(name) != nil && ["scan.json", "numbers.json"].contains {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(name)/\($0)").path)
        }
    }

    /// Takes away what others may do with a folder of this user. A failure is reported and does not stop the app.
    private static func close(_ folder: URL) {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
            guard attributes[.type] as? FileAttributeType == .typeDirectory,
                  (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  let mode = attributes[.posixPermissions] as? Int, mode & 0o077 != 0
            else { return }
            try FileManager.default.setAttributes([.posixPermissions: mode & 0o700], ofItemAtPath: folder.path)
        } catch {
            FileHandle.standardError.write(Data("\(folder.path): \(error.localizedDescription)\n".utf8))
        }
    }
}
