import CleanKit
import Foundation

enum AppClientError: LocalizedError {
    case notRunning
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .notRunning: "The Clean Pictures app did not start. Open it and try again."
        case .failed(let message): message
        }
    }
}

/// Asks the running app to scan or delete, starting it when needed.
struct AppClient {
    let project: Project

    func send(_ command: String, period: Period) async throws -> String {
        let address = try await runningApp()
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(address.port)/api/\(command)")!)
        request.httpMethod = "POST"
        request.setValue(address.token, forHTTPHeaderField: "X-Token")
        request.httpBody = try JSONEncoder().encode(["period": period])
        // Scanning a large period and waiting for the macOS question can both take long.
        request.timeoutInterval = 24 * 3600
        let (data, response) = try await URLSession.shared.data(for: request)
        let answer = try JSONDecoder().decode([String: String].self, from: data)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw AppClientError.failed(answer["error"] ?? "The app reported a problem.")
        }
        return answer["message"] ?? "Done."
    }

    private func runningApp() async throws -> ServerAddress {
        if let address = await responding() { return address }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-g", Bundle.main.bundlePath]
        try open.run()
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(250))
            if let address = await responding() { return address }
        }
        throw AppClientError.notRunning
    }

    /// The saved address may be left over from an earlier run, so it is tried first.
    private func responding() async -> ServerAddress? {
        guard let address = ServerAddress.load(from: project.data) else { return nil }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(address.port)/api/status")!)
        request.setValue(address.token, forHTTPHeaderField: "X-Token")
        request.timeoutInterval = 5
        let response = try? await URLSession.shared.data(for: request).1
        return (response as? HTTPURLResponse)?.statusCode == 200 ? address : nil
    }
}
