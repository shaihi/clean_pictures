import Foundation

/// Where the app keeps its files and how a filter session reaches it.
public enum Installation {
    /// A copy built with `./build-app.sh` keeps its files in the project folder it was built from.
    /// A downloaded copy keeps them in Application Support.
    public static func root(projectDirectory: String?, bundle: URL, applicationSupport: URL, current: URL) -> URL {
        if let projectDirectory { return URL(fileURLWithPath: projectDirectory) }
        guard bundle.pathExtension == "app" else { return current }
        return applicationSupport.appendingPathComponent("Clean Pictures", isDirectory: true)
    }

    /// Writes the `./clean` command into the folder of a downloaded copy. Written again every time,
    /// because the app may have been moved. The project folder has its own, which is left alone.
    public static func writeCommand(in root: URL, executable: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("clean")
        let script = "#!/bin/bash\n# Command line of Clean Pictures. Run without arguments for help.\n"
            + "exec \(shellQuoted(executable.path)) \"${@:-help}\"\n"
        try Data(script.utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    }

    /// The folder that a filter session runs in, with the `./clean` command and nothing else, because Claude may
    /// read whatever is in the folder it runs in.
    public static func prepareSessionFolder(_ folder: URL, executable: URL) throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
        try writeCommand(in: folder, executable: executable)
    }

    public static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
