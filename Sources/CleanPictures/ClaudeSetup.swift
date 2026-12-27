import AppKit
import CleanKit
import SwiftUI

/// Gets Claude Code ready from the window, for people who do not use Terminal.
@MainActor
final class ClaudeSetup: ObservableObject {
    enum Activity { case installing, signingIn }

    @Published private(set) var isMissing = false
    /// The last sign-in found an account without a paid plan.
    @Published private(set) var needsPaidPlan = false
    @Published private(set) var activity: Activity?
    @Published private(set) var problem: String?

    private let claude = ClaudeCode()
    private var task: Task<Void, Error>?

    /// Also called when the user comes back to the app, who may have installed it in another way.
    func check() async {
        guard activity == nil else { return }
        let found = await claude.find() != nil
        if activity == nil { isMissing = !found }
    }

    /// The program to filter with, or nil when the user has to sign in first.
    func program() async throws -> URL? {
        guard activity != .installing else { throw ClaudeError.installing }
        guard let program = await claude.find() else {
            isMissing = true
            throw ClaudeError.missing
        }
        let status = await claude.status()
        needsPaidPlan = status == .noSubscription
        return status == .ready ? program : nil
    }

    func install() async {
        _ = await perform(.installing) { try await $0.install() }
        await check()
    }

    /// Whether the user finished signing in.
    func signIn() async -> Bool {
        defer { NSApplication.shared.activate() } // The browser is in front.
        return await perform(.signingIn) { try await $0.signIn() }
    }

    func cancel() { task?.cancel() }

    func forgetProblem() { problem = nil }

    private func perform(_ activity: Activity, _ work: @escaping @Sendable (ClaudeCode) async throws -> Void) async -> Bool {
        guard self.activity == nil else { return false }
        self.activity = activity
        defer { self.activity = nil }
        problem = nil
        let claude = claude
        let task = Task { try await work(claude) }
        self.task = task
        do {
            try await task.value
            return true
        } catch {
            if !task.isCancelled { problem = error.localizedDescription }
            return false
        }
    }
}

/// Shown above the years only while Claude Code is not installed.
struct InstallBanner: View {
    @ObservedObject var setup: ClaudeSetup

    var body: some View {
        if setup.isMissing {
            let installing = setup.activity == .installing
            HStack(spacing: 14) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(.purple).frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(installing ? "Installing Claude Code…" : "Claude Code is not installed").font(.headline)
                    Text(installing ? "Downloading about 340 MB from Anthropic. You can scan in the meantime."
                                    : "Anthropic's program that suggests what to delete. No password needed.")
                        .font(.callout).foregroundStyle(.secondary)
                    if let problem = setup.problem { ProblemText(problem) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if installing {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { setup.cancel() }
                } else {
                    Button("Install") { Task { await setup.install() } }.buttonStyle(.borderedProminent)
                }
            }
            .bannerFrame(.purple)
        }
    }
}

/// Shown when the user wants to filter but is not signed in.
struct SignInSheet: View {
    @ObservedObject var setup: ClaudeSetup
    let signIn: () -> Void
    let close: () -> Void

    var body: some View {
        let waiting = setup.activity == .signingIn
        VStack(alignment: .leading, spacing: 12) {
            Text(waiting ? "Finish signing in in your browser" : "Sign in to Claude to filter").font(.headline)
            Text(explanation(waiting)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let problem = setup.problem { ProblemText(problem) }
            HStack {
                Link("See plans", destination: URL(string: "https://claude.com/pricing")!)
                Spacer()
                if waiting { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button("Sign In", action: signIn).keyboardShortcut(.defaultAction).disabled(waiting)
            }
            .padding(.top, 6)
        }
        .padding(20)
        .frame(width: 420)
    }

    private func explanation(_ waiting: Bool) -> String {
        if waiting { return "A page has opened there. Allow access, and filtering starts by itself." }
        if setup.needsPaidPlan { return "The account you are signed in with has no paid plan. Use one that has, such as Pro or Max." }
        return "Your browser opens for it. You need a paid Claude plan, such as Pro or Max."
    }
}

private struct ProblemText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
