import AppKit
import CleanKit

/// Opens Terminal with a session that marks one year or month. It asks nothing: pressing the button was the
/// permission. It uses the user's own plan, never a key in the environment.
struct FilterSession {
    let project: Project
    let period: Period
    let assistant: Assistant
    /// The program of the assistant.
    let program: URL

    func open() throws {
        if project.isInstalled, let executable = Bundle.main.executableURL {
            try Installation.writeCommand(in: project.root, executable: executable)
        }
        let file = project.data.appendingPathComponent("filter-\(period).command")
        try FileManager.default.createDirectory(at: project.data, withIntermediateDirectories: true)
        try Data(script.utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        guard NSWorkspace.shared.open(file) else { throw CocoaError(.fileNoSuchFile) }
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

    var script: String {
        """
        #!/bin/bash
        cd \(quoted(project.root.path)) || exit 1
        export CLEAN_DATA=\(quoted(project.data.path))
        \(assistant == .claude ? claudeSession : "\(introduction)\nexec ./clean judge \(period) \(assistant.rawValue)")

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

    /// Claude runs the filter commands itself. It may read pictures and run the two of this period, nothing else.
    /// The session is not saved, because it would contain every picture it looked at. The marks are all that is needed.
    private var claudeSession: String {
        """
        for name in \(assistant.billingVariables.joined(separator: " ")); do
          if [ -n "${!name}" ]; then
            echo "$name is set, so this would be billed outside your subscription. Not started."
            exit 1
          fi
        done
        \(introduction)
        \(quoted(program.path)) -p \(quoted(prompt)) \\
          --model claude-opus-5-6 --effort high --no-session-persistence \\
          --setting-sources project --strict-mcp-config --permission-mode dontAsk \\
          --tools Bash Read \\
          --allowedTools \(quoted("Bash(./clean next \(period))")) \(quoted("Bash(./clean mark \(period) *)")) \\
          --output-format stream-json --verbose < /dev/null | ./clean progress
        """
    }

    private func quoted(_ text: String) -> String { Installation.shellQuoted(text) }
}
