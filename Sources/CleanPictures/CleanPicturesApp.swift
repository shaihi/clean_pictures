import CleanKit
import SwiftUI

struct CleanPicturesApp: App {
    @NSApplicationDelegateAdaptor private var closing: Closing
    @StateObject private var model = AppModel(project: .current())
    @AppStorage(Terms.agreedKey) private var agreed = 0

    var body: some Scene {
        Window("Clean Pictures", id: "main") {
            TermsGate { LibraryView(model: model) }.frame(minWidth: 800, minHeight: 440)
                .onAppear { closing.model = model }
        }
        .defaultSize(width: 960, height: 700)
        // Opens at every start, also when it was closed during a filter and the app quit afterwards.
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        // macOS adds Close (Command-W) to the File menu, but only when the app puts something in it.
        .commands {
            CommandGroup(after: .newItem) {
                Button("Reload Library") { Task { await model.reloadLibrary() } }.keyboardShortcut("r")
                    .disabled(agreed < Terms.version)
            }
            CommandGroup(replacing: .appInfo) { AboutButton() }
            CommandGroup(after: .appInfo) { UpdateCommands(updates: model.updates, isReady: agreed >= Terms.version) }
            CommandGroup(replacing: .help) {
                ReportLink(model: model)
                TermsButton()
            }
        }

        Settings { CandidateSettings(model: model) }

        Window("Terms of Use", id: TermsButton.window) { TermsText().frame(minWidth: 480, minHeight: 360) }
            .defaultSize(width: 680, height: 640)
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
            .commandsRemoved()
    }
}

/// A scan, filter or deletion ends with the app, so quitting asks first. Closing the window leaves it running.
@MainActor
private final class Closing: NSObject, NSApplicationDelegate {
    var model: AppModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { model?.work == nil }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard let model, let work = model.work else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Stop \(work)?"
        alert.informativeText = "What is finished is kept, and you can continue later."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        Task {
            await model.endFilter()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

enum Granularity: String, CaseIterable, Identifiable {
    case years, months
    var id: Self { self }
    var title: String { self == .years ? "Years" : "Months" }
}

/// The whole library, by year or by month.
struct LibraryView: View {
    @ObservedObject var model: AppModel
    @AppStorage("granularity") private var granularity = Granularity.years
    @Environment(\.openWindow) private var openWindow
    @Namespace private var places
    /// A year that got done while its months were shown.
    @State private var celebrated: Period?

    var body: some View {
        VStack(spacing: 0) {
            if let problem = model.problem {
                Banner(icon: "exclamationmark.triangle.fill", color: .orange, text: problem.text, close: { model.problem = nil }) {
                    ReportLink(title: "Report", model: model, problem: problem)
                }
            }
            if let notice = model.notice {
                Banner(icon: "info.circle.fill", color: .accentColor, text: notice) { model.notice = nil }
            }
            UpdateBanner(updates: model.updates, work: model.work)
            InstallBanner(setup: model.setup)
            // The rows show what runs; only the months have no row for a whole year.
            if let job = model.job, !job.running || granularity == .months && job.period.month == nil {
                JobBanner(job: job) { model.dismissJob() }
            }
            content
            if let run = model.filterRun { FilterPanel(run: run, model: model) }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: $granularity) {
                    ForEach(Granularity.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                .help("Clean a whole year at once, or one month at a time")
            }
            ToolbarItem(placement: .primaryAction) { AssistantMenu(model: model, setup: model.setup) }
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await model.reloadLibrary() } } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .help("Count the items in Photos again")
            }
            ToolbarItem(placement: .primaryAction) {
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                    .help("Choose whether favorites, edited items and albums may be suggested for deletion")
            }
        }
        .sheet(isPresented: Binding { model.waitingForSignIn != nil } set: { if !$0 { model.cancelSignIn() } }) {
            SignInSheet(setup: model.setup, signIn: { Task { await model.signIn() } }, close: model.cancelSignIn)
        }
        .onAppear {
            model.showMainWindow = { openWindow(id: "main") }
            model.start()
        }
        .task { await model.setup.check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.setup.check() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.setup.cancel()
        }
    }

    private static let wellDone = "well-done"

    @ViewBuilder private var content: some View {
        if !model.sections.isEmpty {
            ScrollViewReader { scroll in ScrollView {
                LazyVStack(alignment: .leading, spacing: 10, pinnedViews: .sectionHeaders) {
                    LibrarySummary(model: model)
                    if granularity == .years {
                        YearsList(model: model, scroll: scroll)
                    } else {
                        ForEach(model.openYears) { MonthsOfYear(section: $0, model: model) }
                        if !model.doneYears.isEmpty {
                            WellDone(years: model.doneYears, celebrated: celebrated, places: places, showsMonths: true, model: model)
                                .id(Self.wellDone)
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            .onChange(of: model.doneYears.map(\.id)) { before, now in
                guard granularity == .months, let new = now.first(where: { !before.contains($0) }) else { return }
                celebrated = new
                Task { withAnimation { scroll.scrollTo(Self.wellDone, anchor: .top) } }
            }
            .task(id: celebrated) {
                guard celebrated != nil, (try? await Task.sleep(for: .seconds(Confetti.duration))) != nil else { return }
                celebrated = nil
            } }
        } else if model.isLoading {
            ProgressView("Reading your library…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView("No photos to show", systemImage: "photo.on.rectangle.angled",
                                   description: Text("Allow full access to Photos, then press Reload."))
        }
    }
}

/// Chooses who suggests what to delete.
private struct AssistantMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject var setup: AssistantSetup

    var body: some View {
        Menu {
            Picker("Filter with", selection: Binding { model.assistant } set: { choice in Task { await model.choose(choice) } }) {
                ForEach(Assistant.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            // A toolbar would show only the icon.
            Label(model.assistant.model, systemImage: "sparkles").labelStyle(.titleAndIcon)
        }
        .disabled(setup.activity != nil || !model.canFilter)
        .help("Who suggests what to delete. Filter sends small versions of your photos to \(model.assistant.company).")
    }
}

/// The whole library in one line.
private struct LibrarySummary: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let years = model.sections.map(\.year)
        let left = years.compactMap(\.inLibrary).reduce(0, +), deleted = years.map(\.deleted).reduce(0, +)
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Figure(value: left, label: "items")
            if deleted > 0 { Figure(value: deleted, label: "deleted") }
            Spacer()
            ReportLink(model: model).font(.callout)
            if let version = Updates.version {
                Text("Version \(version.description)").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding(.bottom, 4)
    }
}

private struct Figure: View {
    let value: Int
    let label: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value.formatted()).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(label).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
