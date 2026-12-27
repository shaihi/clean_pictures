import CleanKit
import SwiftUI

/// One year in the list of years.
struct YearCard: View {
    let status: PeriodStatus
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 18) {
            Text(String(status.period.year))
                .font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                .frame(width: 78, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                StageLabel(status: status).font(.headline)
                Text(status.detail).font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StepBar(status: status, labels: true).frame(width: 210)
            HStack(spacing: 6) {
                NextButton(status: status, model: model, compact: false)
                StepMenu(status: status, model: model)
            }
            .frame(width: 176, alignment: .trailing)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .card()
    }
}

/// A year heading with a tile for each of its months.
struct MonthsOfYear: View {
    let section: YearSection
    @ObservedObject var model: AppModel

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(section.months) { MonthTile(status: $0, model: model) }
            }
            .padding(.bottom, 12)
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(section.year.period.year)).font(.system(size: 20, weight: .bold, design: .rounded))
                Text(summary).font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.top, 6).padding(.bottom, 2)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var summary: String {
        let done = section.months.filter { $0.stage == .done }.count
        return done == section.months.count ? "All months done" : "\(done) of \(section.months.count) months done"
    }
}

private struct MonthTile: View {
    let status: PeriodStatus
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(status.period.monthName ?? "").font(.headline)
                StageLabel(status: status).font(.callout)
                Text(status.detail).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            StepBar(status: status, labels: false)
            HStack {
                NextButton(status: status, model: model, compact: true)
                Spacer()
                StepMenu(status: status, model: model)
            }
            .controlSize(.small)
        }
        .padding(12)
        .card()
    }
}

/// Says in a few words what is waiting.
private struct StageLabel: View {
    let status: PeriodStatus
    var body: some View {
        Label { Text(status.headline) } icon: {
            // The symbols differ in size; a fixed frame keeps the text beside them aligned.
            Image(systemName: status.stage.icon).foregroundStyle(status.stage.color).imageScale(.small)
                .frame(width: 16, height: 14)
        }
        .labelStyle(TightLabel())
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon; configuration.title }
    }
}

/// Four segments that fill up: scan, filter, review, delete.
private struct StepBar: View {
    let status: PeriodStatus
    let labels: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(Array(zip(["Scan", "Filter", "Review", "Delete"], status.progress)), id: \.0) { name, share in
                VStack(spacing: 4) {
                    Capsule().fill(.quaternary).frame(height: 5)
                        .overlay(alignment: .leading) {
                            GeometryReader { area in
                                Capsule().fill(share >= 1 ? Color.green : .accentColor).frame(width: area.size.width * share)
                            }
                        }
                    if labels { Text(name).font(.caption2).foregroundStyle(share >= 1 ? .secondary : .tertiary) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue(status.headline)
    }
}

/// The one step that makes sense now.
private struct NextButton: View {
    let status: PeriodStatus
    @ObservedObject var model: AppModel
    let compact: Bool

    var body: some View {
        if model.isBusy && model.job?.period == status.period {
            ProgressView().controlSize(.small)
        } else {
            switch status.stage {
            case .scan:
                Button(status.scanned == 0 ? "Scan" : "Scan new") { Task { await model.scan(status.period) } }
                    .disabled(model.isBusy)
            case .filter:
                Button(status.marked > 0 ? "Resume" : compact ? "Filter" : "Filter with \(model.assistant.model)") {
                    Task { await model.filter(status.period) }
                }
                .buttonStyle(.borderedProminent).disabled(model.isOpeningFilter)
            case .review, .approve:
                Button(status.stage == .review ? "Review" : "Approve…") { model.review(status.period) }
                    .buttonStyle(.borderedProminent)
            case .delete:
                Button("Delete \(status.approved.formatted())", role: .destructive) {
                    Task { await model.delete(status.period) }
                }
                .buttonStyle(.borderedProminent).tint(.red).disabled(model.isBusy)
            case .done:
                EmptyView()
            }
        }
    }
}

/// Every step, for going back or doing things in another order.
private struct StepMenu: View {
    let status: PeriodStatus
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            Button(status.scanned == 0 ? "Scan" : "Scan Again") { Task { await model.scan(status.period) } }
                .disabled(model.isBusy)
            Button(status.marked > 0 && !status.isFiltered ? "Resume Filter" : "Filter with \(model.assistant.model)") {
                Task { await model.filter(status.period) }
            }
            .disabled(status.toMark == 0 || status.isFiltered || model.isOpeningFilter)
            Button("Review") { model.review(status.period) }
                .disabled(status.suggested == 0 || !status.hasPreviews)
            Divider()
            Button("Delete Approved", role: .destructive) { Task { await model.delete(status.period) } }
                .disabled(status.approved == 0 || model.isBusy)
        } label: {
            Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("All steps").accessibilityLabel("All steps of \(status.period.title)")
    }
}

private extension PeriodStatus.Stage {
    var icon: String {
        switch self {
        case .scan: "circle.dashed"
        case .filter: "sparkles"
        case .review: "eye.fill"
        case .approve: "checkmark.seal.fill"
        case .delete: "trash.fill"
        case .done: "checkmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .scan: .secondary
        case .filter: .purple
        case .review, .approve: .orange
        case .delete: .red
        case .done: .green
        }
    }
}

private extension View {
    func card() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator.opacity(0.6)))
    }
}
