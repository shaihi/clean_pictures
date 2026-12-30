import CleanKit
import SwiftUI

/// One year in the list of years. A year that was not started, or is done, takes little room.
struct YearCard: View {
    let status: PeriodStatus
    @ObservedObject var model: AppModel

    var body: some View {
        let isOpen = status.isStarted && status.stage != .done
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                Text(String(status.period.year)).font(.system(size: isOpen ? 28 : 20, weight: .bold, design: .rounded)).monospacedDigit()
                if isOpen { SizeText(status: status) }
            }
            .frame(width: 92, alignment: .leading)
            if isOpen {
                Stepper(status: status, isSmall: false).frame(maxWidth: 380)
                Spacer(minLength: 0)
            } else {
                SizeText(status: status)
                Spacer()
            }
            NextStep(status: status, model: model)
            StepMenu(status: status, model: model)
        }
        .padding(.horizontal, 16).padding(.vertical, isOpen ? 14 : 7)
        .card()
    }
}

/// A year heading with a tile for each month that needs something, and slim strips for those that are done.
struct MonthsOfYear: View {
    let section: YearSection
    @ObservedObject var model: AppModel
    @State private var celebrated: Period?
    @Namespace private var places
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = section.months.filter { !model.isDone($0) }, done = section.months.filter(model.isDone)
        Section {
            VStack(spacing: 10) {
                if !open.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 10, alignment: .top)], spacing: 10) {
                        ForEach(open) { month in
                            MonthTile(status: month, model: model)
                                .matchedGeometryEffect(id: month.id, in: places, properties: .position)
                        }
                    }
                }
                if !done.isEmpty {
                    DoneMonths(months: done, celebrated: celebrated, places: places, model: model)
                        .transition(.identity).zIndex(1)
                }
            }
            .padding(.bottom, 12)
            // A month that gets done flies to the strips.
            .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.25), value: open.map(\.id))
            .onChange(of: done.map(\.id)) { before, now in
                if let new = now.first(where: { !before.contains($0) }) { celebrated = new }
            }
            .task(id: celebrated) {
                guard celebrated != nil, (try? await Task.sleep(for: .seconds(Confetti.duration))) != nil else { return }
                celebrated = nil
            }
        } header: {
            Text(String(section.year.period.year)).font(.system(size: 20, weight: .bold, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6).padding(.bottom, 2)
                .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}

private struct MonthTile: View {
    let status: PeriodStatus
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(status.period.monthName ?? "").font(.headline)
                Spacer()
                SizeText(status: status)
            }
            Stepper(status: status, isSmall: true)
            HStack {
                NextStep(status: status, model: model)
                Spacer()
                StepMenu(status: status, model: model)
            }
            .controlSize(.small).frame(height: 26)
        }
        .padding(12)
        .card()
    }
}

/// How many items there are, or how much smaller it became.
private struct SizeText: View {
    let status: PeriodStatus

    var body: some View {
        HStack(spacing: 4) {
            if status.stage == .done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
            Text(status.stage == .done && status.deleted > 0 ? "\(status.deleted.formatted()) deleted" : status.size)
        }
        .font(.callout).foregroundStyle(.secondary).lineLimit(1).help(status.detail)
    }
}

private extension View {
    func card() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator.opacity(0.6)))
    }
}
