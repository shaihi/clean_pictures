import CleanKit
import SwiftUI

struct CleanPicturesApp: App {
    @StateObject private var model = AppModel(project: .current())

    var body: some Scene {
        Window("Clean Pictures", id: "main") {
            LibraryView(model: model).frame(minWidth: 700, minHeight: 440)
        }
        .defaultSize(width: 880, height: 700)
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

    var body: some View {
        VStack(spacing: 0) {
            if let problem = model.problem {
                Banner(icon: "exclamationmark.triangle.fill", color: .orange, text: problem) { model.problem = nil }
            }
            if let notice = model.notice {
                Banner(icon: "info.circle.fill", color: .accentColor, text: notice) { model.notice = nil }
            }
            InstallBanner(setup: model.setup)
            if let job = model.job { JobBanner(job: job) { model.dismissJob() } }
            content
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
        }
        .sheet(isPresented: Binding { model.waitingForSignIn != nil } set: { if !$0 { model.cancelSignIn() } }) {
            SignInSheet(setup: model.setup, signIn: { Task { await model.signIn() } }, close: model.cancelSignIn)
        }
        .task { await model.start() }
        .task { await model.setup.check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.setup.check() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.setup.cancel()
        }
    }

    @ViewBuilder private var content: some View {
        if !model.sections.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10, pinnedViews: .sectionHeaders) {
                    LibrarySummary(sections: model.sections, granularity: granularity)
                    if granularity == .years {
                        ForEach(model.sections) { YearCard(status: $0.year, model: model) }
                    } else {
                        ForEach(model.sections) { MonthsOfYear(section: $0, model: model) }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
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
        Picker("Filter with", selection: Binding { model.assistant } set: { choice in Task { await model.choose(choice) } }) {
            ForEach(Assistant.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .disabled(setup.activity != nil || model.isOpeningFilter)
        .help("Who suggests what to delete. Filter sends small versions of your photos to \(model.assistant.company).")
    }
}

/// Three figures about the whole library.
private struct LibrarySummary: View {
    let sections: [YearSection]
    let granularity: Granularity

    var body: some View {
        let years = sections.map(\.year)
        let left = years.compactMap(\.inLibrary).reduce(0, +)
        let videos = years.compactMap(\.videosInLibrary).reduce(0, +)
        let deleted = years.map(\.deleted).reduce(0, +)
        let periods = granularity == .years ? years : sections.flatMap(\.months)
        let done = periods.filter { $0.stage == .done }.count
        HStack(spacing: 10) {
            Figure(value: left.formatted(), label: "\((left - videos).formatted()) photos, \(videos.formatted()) videos")
            Figure(value: deleted.formatted(), label: "deleted so far" + share(deleted, of: left + deleted))
            Figure(value: "\(done) of \(periods.count)", label: "\(granularity.rawValue) done")
        }
        .padding(.bottom, 6)
    }

    private func share(_ part: Int, of total: Int) -> String {
        part > 0 ? " (\((Double(part) / Double(total)).formatted(.percent.precision(.fractionLength(0...1)))))" : ""
    }
}

private struct Figure: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(label).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
