import Foundation

/// What the Antigravity CLI keeps of every question: the text and copies of the pictures. It has no option to keep
/// nothing, and its own command to delete a conversation leaves the pictures, so the app removes what it caused.
struct GeminiHistory: Sendable {
    let home: URL
    private var data: URL { home.appendingPathComponent(".gemini/antigravity-cli") }
    private var projects: URL { home.appendingPathComponent(".gemini/config/projects") }

    /// The last conversation in a folder. The program writes this down at the start, so it is known after a stop too.
    func conversation(in folder: URL) -> String? {
        guard let content = try? Data(contentsOf: data.appendingPathComponent("cache/last_conversations.json")),
              let all = try? JSONDecoder().decode([String: String].self, from: content),
              let id = all.first(where: { URL(fileURLWithPath: $0.key).lastPathComponent == folder.lastPathComponent })?.value,
              UUID(uuidString: id) != nil // It becomes part of a path that is deleted.
        else { return nil }
        return id
    }

    /// Removes what is left of a conversation and of the project that was made for its folder.
    func removeFiles(of conversation: String, in folder: URL) {
        let files = FileManager.default
        let own = ["brain/\(conversation)"] + ["", "-shm", "-wal"].map { "conversations/\(conversation).db\($0)" }
        let made = ((try? files.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []).filter {
            $0.pathExtension == "json" && (try? String(contentsOf: $0, encoding: .utf8))?.contains(folder.lastPathComponent) == true
        }
        for file in own.map(data.appendingPathComponent) + made where files.fileExists(atPath: file.path) {
            try? files.removeItem(at: file)
        }
    }
}

extension AssistantProgram {
    /// Also runs to its end when the filter is being stopped.
    func forget(_ question: Question, program: URL) async {
        guard assistant == .gemini else { return }
        let history = GeminiHistory(home: home)
        guard let id = history.conversation(in: question.folder) else { return }
        await Task {
            _ = try? await run(program, ["conversations", "clean", "--yes", id], limit: 30, keepsInputOpen: false)
            history.removeFiles(of: id, in: question.folder)
        }.value
    }
}
