import CleanKit
import Foundation

/// Folders of this tool. The app bundle remembers the project folder it was built from.
struct Project {
    let root: URL
    let data: URL
    /// Set for trial runs on a folder of files instead of Photos.
    let trialFolder: URL?

    static func current(environment: [String: String] = ProcessInfo.processInfo.environment) -> Project {
        let root = (Bundle.main.object(forInfoDictionaryKey: "CleanProjectDirectory") as? String)
            .map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let data = environment["CLEAN_DATA"].map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("data")
        return Project(root: root, data: data, trialFolder: environment["CLEAN_TRIAL_FOLDER"].map { URL(fileURLWithPath: $0) })
    }

    var library: any PhotoLibrary { trialFolder.map { FolderLibrary(folder: $0) } ?? PhotoKitLibrary() }

    func reviewPage() throws -> Data {
        guard let url = Bundle.main.url(forResource: "review", withExtension: "html") ?? ReviewPage.developmentURL
        else { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: url)
    }
}
