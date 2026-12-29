import CleanKit
import Foundation

/// Folders of this tool.
struct Project {
    let root: URL
    let data: URL
    /// True for a downloaded copy, which has no project folder.
    let isInstalled: Bool
    /// Set for trial runs on a folder of files instead of Photos.
    let trialFolder: URL?

    static func current(environment: [String: String] = ProcessInfo.processInfo.environment) -> Project {
        let builtFrom = Bundle.main.object(forInfoDictionaryKey: "CleanProjectDirectory") as? String
        let root = Installation.root(
            projectDirectory: builtFrom, bundle: Bundle.main.bundleURL, applicationSupport: .applicationSupportDirectory,
            current: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        let data = environment["CLEAN_DATA"].map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("data")
        return Project(root: root, data: data, isInstalled: builtFrom == nil && Bundle.main.bundleURL.pathExtension == "app",
                       trialFolder: environment["CLEAN_TRIAL_FOLDER"].map { URL(fileURLWithPath: $0) })
    }

    var library: any PhotoLibrary { trialFolder.map { FolderLibrary(folder: $0) } ?? PhotoKitLibrary() }

    func pages() throws -> [WebPage: Data] {
        try Dictionary(uniqueKeysWithValues: WebPage.allCases.map { page in
            guard let url = Bundle.main.url(forResource: page.rawValue, withExtension: "html") ?? page.developmentURL
            else { throw CocoaError(.fileNoSuchFile) }
            return (page, try Data(contentsOf: url))
        })
    }
}
