import AppKit
import CleanKit

/// Opens Terminal with an Opus session that marks one year or month. It asks nothing (`-p`): pressing the button
/// was the permission. It uses the Claude subscription, unless a key in the environment says otherwise.
struct FilterSession {
    let project: Project
    let period: Period
    /// Claude Code.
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

    /// The session may read pictures and run the two filter commands of this period, nothing else.
    var script: String {
        """
        #!/bin/bash
        cd \(quoted(project.root.path)) || exit 1
        export CLEAN_DATA=\(quoted(project.data.path))
        for name in \(ClaudeCode.billingVariables.joined(separator: " ")); do
          if [ -n "${!name}" ]; then
            echo "$name is set, so this would be billed outside your subscription. Not started."
            exit 1
          fi
        done
        clear
        echo "Claude is marking \(period.title). This can take a while, and nothing is deleted."
        echo "To stop, close this window. Resume in Clean Pictures continues later."
        echo
        \(quoted(program.path)) -p \(quoted(prompt)) \\
          --model claude-opus-5-6 --effort high --name \(quoted("Filter \(period)")) \\
          --setting-sources project --strict-mcp-config --permission-mode dontAsk \\
          --tools Bash Read \\
          --allowedTools \(quoted("Bash(./clean next \(period))")) \(quoted("Bash(./clean mark \(period) *)")) \\
          --output-format stream-json --verbose < /dev/null | ./clean progress

        """
    }

    private func quoted(_ text: String) -> String { Installation.shellQuoted(text) }
}
