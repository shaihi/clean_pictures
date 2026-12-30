import CleanKit
import SwiftUI

/// The months of one year that are done, each a slim strip in its own color.
struct DoneMonths: View {
    let months: [PeriodStatus]
    /// The one that just got done.
    var celebrated: Period?
    let places: Namespace.ID
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 10)], spacing: 5) {
            ForEach(months) { month in
                let isNew = month.id == celebrated && !reduceMotion
                DoneMonth(status: month, isNew: isNew, model: model)
                    .scaleEffect(isNew ? 1.08 : 1)
                    .overlay { if isNew { Confetti(count: 45, power: 0.55).frame(width: 500, height: 420).allowsHitTesting(false) } }
                    .animation(.spring(duration: 0.6, bounce: 0.5), value: isNew)
                    .matchedGeometryEffect(id: month.id, in: places, properties: .position)
                    // Solid during the whole flight.
                    .transition(.identity)
                    .zIndex(isNew ? 1 : 0)
            }
        }
    }
}

private struct DoneMonth: View {
    let status: PeriodStatus
    let isNew: Bool
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.seal.fill").font(.caption)
                .symbolEffect(.bounce, options: .repeat(2), value: isNew)
            Text(status.period.monthName ?? "").fontWeight(.semibold)
            Spacer(minLength: 4)
            Text(status.doneText).font(.caption).monospacedDigit()
            StepMenu(status: status, model: model)
        }
        .font(.callout).lineLimit(1)
        .padding(.leading, 10).padding(.trailing, 4)
        .frame(height: 24)
        .doneStyle(hue: .doneHue((status.period.month ?? 1) - 1, of: 12), cornerRadius: 7)
        .help(status.detail)
    }
}

extension PeriodStatus {
    var doneText: String { deleted > 0 ? "\(deleted.formatted()) deleted" : "Everything kept" }
}

extension Double {
    /// From green over blue and purple to orange, however many there are.
    static func doneHue(_ index: Int, of count: Int) -> Double {
        (0.40 + 0.68 * Double(index) / Double(max(count, 6))).truncatingRemainder(dividingBy: 1)
    }
}

extension View {
    /// White on a color, for what is finished.
    func doneStyle(hue: Double, cornerRadius: CGFloat) -> some View {
        func color(_ hue: Double) -> Color {
            Color(hue: hue.truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 0.62)
        }
        return foregroundStyle(.white)
            .background(LinearGradient(colors: [color(hue), color(hue + 0.09)], startPoint: .leading, endPoint: .trailing),
                        in: .rect(cornerRadius: cornerRadius))
            // The menu is light on every color.
            .environment(\.colorScheme, .dark)
    }
}
