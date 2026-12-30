import AppKit
import CleanKit
import SwiftUI

/// Looks for a new version once a day and when the user asks, and installs it when the user says so.
@MainActor
final class Updates: ObservableObject {
    enum State: Equatable {
        case idle, checking, installing
        case available(Release)
        case message(String)
    }

    /// Nil when running without an app bundle, as `swift run` does.
    nonisolated static let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init)
    static let automaticKey = "checksForUpdates"
    private static let lastKey = "lastUpdateCheck", day: TimeInterval = 86_400

    @Published private(set) var state = State.idle
    /// A copy built from source is not replaced by a download, which keeps its files elsewhere.
    let canInstall: Bool
    /// Whether a restart would interrupt something.
    var isWorking: () -> Bool = { false }
    private let updater = version.map { Updater(current: $0) }
    /// What the user has closed, until the next start.
    private var dismissed: Release?

    init(canInstall: Bool) { self.canInstall = canInstall }

    var isBusy: Bool { state == .checking || state == .installing }

    func start() {
        UserDefaults.standard.register(defaults: [Self.automaticKey: true])
        Task {
            while true {
                await checkWhenDue()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// Says nothing when it fails: the user did not ask, and it tries again.
    private func checkWhenDue() async {
        let saved = UserDefaults.standard
        guard saved.bool(forKey: Self.automaticKey), state == .idle, let updater,
              abs(Date.now.timeIntervalSinceReferenceDate - saved.double(forKey: Self.lastKey)) > Self.day else { return }
        guard let found = try? await updater.newer() else { return remember() }
        remember()
        if state == .idle, found != dismissed { state = .available(found) }
    }

    private func remember() { UserDefaults.standard.set(Date.now.timeIntervalSinceReferenceDate, forKey: Self.lastKey) }

    func check() async {
        guard !isBusy, let updater, let version = Self.version else { return }
        state = .checking
        do {
            let found = try await updater.newer()
            remember()
            state = found.map(State.available) ?? .message("Clean Pictures \(version) is the newest version.")
        } catch { state = .message(error.localizedDescription) }
    }

    func install(_ release: Release) async {
        guard canInstall, !isBusy, let updater else { return }
        state = .installing
        do {
            try await updater.install(release, over: Bundle.main.bundleURL)
            // Something may have started during the download. Quitting would have to ask, which cannot work from here.
            guard !isWorking() else {
                state = .message("The new version is installed. It starts when you quit the app and open it again.")
                return
            }
            try Self.openAfterQuitting(Bundle.main.bundleURL)
            NSApplication.shared.terminate(nil)
        } catch { state = .message(error.localizedDescription) }
    }

    func dismiss() {
        if case .available(let release) = state { dismissed = release }
        state = .idle
    }

    /// Waits up to a minute for this app to end, and gives up after that.
    private static func openAfterQuitting(_ app: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "for i in $(seq 300); do kill -0 \"$1\" 2>/dev/null || exec /usr/bin/open \"$2\"; sleep 0.2; done",
                             "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try process.run()
    }
}

struct UpdateBanner: View {
    @ObservedObject var updates: Updates
    /// What a restart would interrupt.
    let work: String?

    var body: some View {
        switch updates.state {
        case .idle: EmptyView()
        case .checking, .installing:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(updates.state == .checking ? "Looking for a new version…" : "Installing the new version. The app restarts by itself.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .bannerFrame(.accentColor)
        case .message(let text): Banner(icon: "info.circle.fill", color: .accentColor, text: text, close: updates.dismiss)
        case .available(let release): offer(release)
        }
    }

    private func offer(_ release: Release) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
            Text("Clean Pictures \(release.version?.description ?? release.tag) is available.")
                .frame(maxWidth: .infinity, alignment: .leading)
            Link("What's New", destination: release.page)
            if updates.canInstall {
                Button("Update and Restart") { Task { await updates.install(release) } }
                    .buttonStyle(.borderedProminent).disabled(work != nil)
                    .help(work.map { "Wait until \($0) is done" } ?? "Accept the group you are reviewing first")
            }
            Button(action: updates.dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Not now").accessibilityLabel("Not now")
        }
        .bannerFrame(.green)
    }
}

/// In the app menu.
struct UpdateCommands: View {
    @ObservedObject var updates: Updates
    let isReady: Bool
    @AppStorage(Updates.automaticKey) private var isAutomatic = true

    var body: some View {
        Button("Check for Updates…") { Task { await updates.check() } }.disabled(!isReady || updates.isBusy || Updates.version == nil)
        Toggle("Check for Updates Automatically", isOn: $isAutomatic)
    }
}
