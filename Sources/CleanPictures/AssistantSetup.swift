import AppKit
import CleanKit
import SwiftUI

/// Gets the program of the chosen assistant ready from the window, for people who do not use Terminal.
@MainActor
final class AssistantSetup: ObservableObject {
    enum Activity { case installing, signingIn }

    @Published private(set) var isMissing = false
    /// The account that is signed in cannot be used, for example because it has no paid plan.
    @Published private(set) var hasUnsuitableAccount = false
    @Published private(set) var activity: Activity?
    @Published private(set) var problem: String?

    @Published private(set) var assistant: Assistant
    private var program: AssistantProgram { AssistantProgram(assistant) }
    private var task: Task<Void, Error>?

    init(_ assistant: Assistant) { self.assistant = assistant }

    /// Not possible while one is being installed or signed in to.
    func use(_ assistant: Assistant) async {
        guard activity == nil else { return }
        self.assistant = assistant
        isMissing = false
        hasUnsuitableAccount = false
        problem = nil
        await check()
    }

    /// Also called when the user comes back to the app, who may have installed it in another way.
    func check() async {
        guard activity == nil else { return }
        let checked = assistant
        let found = await program.find() != nil
        if activity == nil, assistant == checked { isMissing = !found }
    }

    /// The program to filter with, or nil when the user has to sign in first.
    func readyProgram() async throws -> URL? {
        guard activity != .installing else { throw AssistantError.installing(assistant) }
        guard let found = await program.find() else {
            isMissing = true
            throw AssistantError.missing(assistant)
        }
        let status = await program.status()
        hasUnsuitableAccount = status == .noSubscription
        return status == .ready ? found : nil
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

    private func perform(_ activity: Activity, _ work: @escaping @Sendable (AssistantProgram) async throws -> Void) async -> Bool {
        guard self.activity == nil else { return false }
        self.activity = activity
        defer { self.activity = nil }
        problem = nil
        let program = program
        let task = Task { try await work(program) }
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

/// Shown above the years only while the program of the chosen assistant is not installed.
struct InstallBanner: View {
    @ObservedObject var setup: AssistantSetup

    var body: some View {
        if setup.isMissing {
            let installing = setup.activity == .installing, assistant = setup.assistant
            HStack(spacing: 14) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(.purple).frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(installing ? "Installing \(assistant.program)…" : "\(assistant.program) is not installed").font(.headline)
                    Text(installing ? "It takes about \(assistant.megabytes) MB. You can scan in the meantime."
                                    : "\(assistant.company)'s program that suggests what to delete. No password needed.")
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
    @ObservedObject var setup: AssistantSetup
    let signIn: () -> Void
    let close: () -> Void

    var body: some View {
        let waiting = setup.activity == .signingIn
        VStack(alignment: .leading, spacing: 12) {
            Text(waiting ? "Finish signing in in your browser" : "Sign in to \(setup.assistant.account) to filter").font(.headline)
            Text(explanation(waiting)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let problem = setup.problem { ProblemText(problem) }
            HStack {
                Link("See plans", destination: setup.assistant.plans)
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
        if setup.hasUnsuitableAccount { return setup.assistant.unsuitableAccount }
        return "Your browser opens for it. \(setup.assistant.planAdvice)"
    }
}

private struct ProblemText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
