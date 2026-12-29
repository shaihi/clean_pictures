import CleanKit
import SwiftUI

/// Five steps in a line: what is done is green, the one to do now stands out.
struct Stepper: View {
    let status: PeriodStatus
    let isSmall: Bool

    private static let steps = [("Scan", "magnifyingglass"), ("Review hidden", "eye.slash"), ("Filter", "sparkles"),
                                ("Review", "hand.thumbsup"), ("Delete", "trash")]

    var body: some View {
        let progress = status.progress, size: CGFloat = isSmall ? 20 : 28
        HStack(spacing: 0) {
            ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                if index > 0 {
                    Rectangle().fill(progress[index - 1] >= 1 ? AnyShapeStyle(.green) : AnyShapeStyle(.quaternary)).frame(height: 2)
                }
                Step(icon: step.1, share: progress[index], isCurrent: index == current, size: size).help(step.0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue(status.headline)
    }

    private var current: Int? {
        switch status.stage {
        case .scan: 0
        case .check: 1
        case .filter: 2
        case .review, .approve: 3
        case .delete: 4
        case .done: nil
        }
    }
}

private struct Step: View {
    let icon: String
    let share: Double
    let isCurrent: Bool
    let size: CGFloat

    var body: some View {
        let isDone = share >= 1
        ZStack {
            Circle().fill(isDone ? AnyShapeStyle(.green) : isCurrent ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.quaternary.opacity(0.5)))
            if !isDone, isCurrent || share > 0 {
                Circle().strokeBorder(Color.accentColor.opacity(isCurrent ? 0.35 : 0), lineWidth: 2)
                Circle().inset(by: 1).trim(from: 0, to: share).rotation(.degrees(-90))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            Image(systemName: isDone ? "checkmark" : icon)
                .font(.system(size: size * 0.42, weight: isDone ? .bold : .semibold))
                .foregroundStyle(isDone ? AnyShapeStyle(.white) : isCurrent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
        }
        .frame(width: size, height: size)
    }
}

/// The one thing to do now, or how far the work is.
struct NextStep: View {
    let status: PeriodStatus
    @ObservedObject var model: AppModel

    var body: some View {
        if let activity = model.activity(of: status) {
            VStack(alignment: .trailing, spacing: 4) {
                if let share = activity.share { ProgressView(value: share) } else { ProgressView().progressViewStyle(.linear) }
                Text(activity.text).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 116)
        } else if model.isWaitingForCheck(status.period) {
            Button("Review hidden") { model.openCheck() }.buttonStyle(.borderedProminent)
        } else {
            button
        }
    }

    @ViewBuilder private var button: some View {
        switch status.stage {
        case .scan:
            Button(status.unfinished > 0 ? "Resume scan" : status.scanned == 0 ? "Scan" : "Scan \(status.new.formatted()) new") {
                Task { await model.scan(status.period) }
            }
            .disabled(model.isBusy)
        case .check:
            Button("Review hidden") { Task { await model.filter(status.period) } }
                .buttonStyle(.borderedProminent).disabled(!model.canFilter)
                .help("This Mac looks for nudity. You decide what stays hidden before anything is sent.")
        case .filter:
            Button(status.marked > 0 ? "Resume" : "Filter") { Task { await model.filter(status.period) } }
                .buttonStyle(.borderedProminent).disabled(!model.canFilter)
        case .review, .approve:
            Button(status.stage == .review ? "Review \(status.leftToReview.formatted())" : "Approve \(status.chosen.formatted())") {
                model.open(.review, status.period)
            }
            .buttonStyle(.borderedProminent)
        case .delete:
            Button("Delete \(status.approved.formatted())", role: .destructive) { Task { await model.delete(status.period) } }
                .buttonStyle(.borderedProminent).tint(.red).disabled(model.isBusy)
        case .done:
            EmptyView()
        }
    }
}

/// Every step, for going back or doing things in another order.
struct StepMenu: View {
    let status: PeriodStatus
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            Button(status.unfinished > 0 ? "Resume Scan" : status.scanned == 0 ? "Scan" : "Scan Again") { Task { await model.scan(status.period) } }
                .disabled(model.isBusy)
            Button("Review Hidden") { Task { await model.reviewHidden(status) } }
                .disabled(status.scanned == 0 || status.isFiltered && status.hidden == 0)
            Button(status.marked > 0 && !status.isFiltered ? "Resume Filter" : "Filter") { Task { await model.filter(status.period) } }
                .disabled(status.toMark == 0 || status.isFiltered || !model.canFilter)
            Button("Review") { model.open(.review, status.period) }
                .disabled(status.suggested == 0 || !status.hasPreviews)
            Divider()
            Button("Delete Approved", role: .destructive) { Task { await model.delete(status.period) } }
                .disabled(status.approved == 0 || model.isBusy)
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 22, height: 22)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("All steps").accessibilityLabel("All steps of \(status.period.title)")
    }
}
