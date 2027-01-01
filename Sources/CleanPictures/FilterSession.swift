import AppKit
import CleanKit

/// A session that marks one year or month, in the app or in Terminal. It asks nothing: pressing the button was the
/// permission. It uses the user's own plan, never a key in the environment.
struct FilterSession {
    let project: Project
    let period: Period
    let assistant: Assistant
    /// The program of the assistant.
    let program: URL

    /// Runs it as a part of the app until it ends or the task is cancelled.
    func run(onLine: @escaping @Sendable (String) async -> Void) async throws {
        try prepare()
        // Removing the copies that Antigravity keeps can take half a minute.
        try await LiveProcess(executable: URL(fileURLWithPath: "/bin/bash"), arguments: ["-c", script(inTerminal: false)],
                              grace: assistant == .claude ? 5 : 40)
            .run(onLine: onLine)
    }

    /// Opens it in Terminal, for the command line.
    func open() throws {
        try prepare()
        let file = project.data.appendingPathComponent("filter-\(period).command")
        try FileManager.default.createDirectory(at: project.data, withIntermediateDirectories: true)
        try Data(script(inTerminal: true).utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        guard NSWorkspace.shared.open(file) else { throw CocoaError(.fileNoSuchFile) }
    }

    private func prepare() throws {
        guard try !store.isBeingFiltered() else { throw FilterError.alreadyFiltering(period) }
        guard try PrivacyCheck(store: store).isDone() else { throw FilterError.notChecked(period) }
        try YearStore.removeOldSheets(in: project.data)
        // Claude only accepts a folder that exists.
        try store.prepare()
        guard let executable = Bundle.main.executableURL else { throw CocoaError(.fileNoSuchFile) }
        if project.isInstalled { try Installation.writeCommand(in: project.root, executable: executable) }
        try Installation.prepareSessionFolder(folder, executable: executable)
    }

    private var prompt: String {
        """
        Mark the photos and videos of \(period). Run `./clean next \(period)`, read the sheet it names, \
        judge every item by the rules it prints, and record the marks with \
        `./clean mark \(period) '<the JSON on one line>'`, which prints the next batch. \
        Run one command per call, exactly in this form. Repeat until it prints DONE, then give a three-line summary. Do not ask questions and do not stop early. \
        If `mark` reports a problem, fix the JSON and send the batch again. You only mark; you never delete.
        """
    }

    func script(inTerminal: Bool) -> String {
        """
        #!/bin/bash
        cd \(quoted(folder.path)) || exit 1
        export CLEAN_DATA=\(quoted(project.data.path))
        # An app started from Finder knows few folders. A program may need others from its own folder.
        export PATH=\(quoted(program.deletingLastPathComponent().path)):"$PATH":/usr/bin:/bin:/usr/sbin:/sbin
        \(inTerminal ? introduction : "")
        \(assistant == .claude ? claudeSession(isDetailed: !inTerminal) : "exec ./clean judge \(period) \(assistant.rawValue)")

        """
    }

    private var introduction: String {
        """
        clear
        echo "\(assistant.title) is marking \(period.title). This can take a while, and nothing is deleted."
        echo "To stop, close this window. Resume in Clean Pictures continues later."
        echo
        """
    }

    /// Claude runs the filter commands itself. It may open the pictures of the current batch and run the two of this period, nothing else.
    /// The session is not saved, because it would contain every picture it looked at. The marks are all that is needed.
    private func claudeSession(isDetailed: Bool) -> String {
        """
        for name in \(assistant.billingVariables.joined(separator: " ")); do
          if [ -n "${!name}" ]; then
            echo "$name is set, so your photos could be sent elsewhere or billed outside your subscription. Not started."
            exit 1
          fi
        done
        ./clean hold \(period) \(quoted(program.path)) -p \(quoted(prompt)) \\
          --model claude-opus-5-6 --effort high --no-session-persistence \\
          --setting-sources project --settings \(quoted(Assistant.claudeSettings)) --strict-mcp-config --permission-mode dontAsk \\
          --tools Bash Read --add-dir \(quoted(store.sheets.resolvingSymlinksInPath().path)) \\
          --allowedTools \(quoted("Bash(./clean next \(period))")) \(quoted("Bash(./clean mark \(period) *)")) \\
          --disallowedTools \(closedFolders.map(quoted).joined(separator: " ")) \\
          --output-format stream-json --verbose < /dev/null | ./clean progress\(isDetailed ? " detailed" : "")
        """
    }

    /// Outside the project and the data, which hold files that no model may read, such as the token of the server.
    private var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("clean-session-\(period)", isDirectory: true)
    }

    private var store: YearStore { YearStore(dataDirectory: project.data, period: period) }

    /// Rules against opening any picture that is not in the folder of the batch, such as a hidden one. The data is not
    /// in the folder that Claude runs in, so this is a second lock.
    private var closedFolders: [String] {
        let places = Set([project.data.standardizedFileURL.path, project.data.resolvingSymlinksInPath().path]).sorted()
        return places.flatMap { place in YearStore.closedFolders.map { "Read(/\(place)/**/\($0)/**)" } }
    }

    private func quoted(_ text: String) -> String { Installation.shellQuoted(text) }
}
