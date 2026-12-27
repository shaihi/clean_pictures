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
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await model.reloadLibrary() } } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .help("Count the items in Photos again")
            }
        }
        .task { await model.start() }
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

/// Three figures about the whole library.
private struct LibrarySummary: View {
    let sections: [YearSection]
    let granularity: Granularity

    var body: some View {
        let years = sections.map(\.year)
        let left = years.compactMap(\.inLibrary).reduce(0, +)
        let deleted = years.map(\.deleted).reduce(0, +)
        let periods = granularity == .years ? years : sections.flatMap(\.months)
        let done = periods.filter { $0.stage == .done }.count
        HStack(spacing: 10) {
            Figure(value: left.formatted(), label: "in Photos")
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
