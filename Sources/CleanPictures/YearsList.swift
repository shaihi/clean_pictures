import CleanKit
import SwiftUI

/// The years to work on, and below them the stack of those that are done. A year that gets done flies there.
struct YearsList: View {
    @ObservedObject var model: AppModel
    let scroll: ScrollViewProxy
    @State private var celebrated: Period?
    @Namespace private var places
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let done = model.doneYears
        // Not lazy, because a year can only fly to a place that exists.
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.openYears) { section in
                YearCard(status: section.year, model: model)
                    .matchedGeometryEffect(id: section.id, in: places, properties: .position)
            }
            if !done.isEmpty {
                WellDone(years: done, celebrated: celebrated, places: places, model: model).transition(.identity)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 1.1, bounce: 0.25), value: model.openYears.map(\.id))
        .onChange(of: done.map(\.id)) { before, now in
            if let new = now.first(where: { !before.contains($0) }) { celebrate(new) }
        }
        .task(id: celebrated) {
            guard celebrated != nil, (try? await Task.sleep(for: .seconds(Confetti.duration))) != nil else { return }
            celebrated = nil
        }
    }

    private func celebrate(_ year: Period) {
        celebrated = year
        // The new row has its place only after this update.
        Task {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.9)) { scroll.scrollTo(WellDone.rowID(year), anchor: .center) }
        }
    }
}

/// The years that are done, each in its own color.
private struct WellDone: View {
    let years: [YearSection]
    let celebrated: Period?
    let places: Namespace.ID
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func rowID(_ year: Period) -> String { "done-\(year)" }

    var body: some View {
        let deleted = years.map(\.year.deleted).reduce(0, +)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "trophy.fill").foregroundStyle(.yellow.gradient)
                    .symbolEffect(.bounce, options: .repeat(2), value: celebrated)
                Text("Well done!").fontWeight(.bold)
                Text("\(years.count.formatted()) \(years.count == 1 ? "year" : "years") finished" + (deleted > 0 ? ", \(deleted.formatted()) deleted" : ""))
                    .font(.callout).foregroundStyle(.secondary)
            }
            .font(.system(size: 18, design: .rounded))
            .padding(.top, 14).padding(.bottom, 4)
            .accessibilityElement(children: .combine)
            ForEach(Array(years.enumerated()), id: \.element.id) { index, section in
                let isNew = section.id == celebrated
                DoneYear(status: section.year, hue: hue(index), model: model)
                    .scaleEffect(isNew && !reduceMotion ? 1.03 : 1)
                    .overlay { if isNew, !reduceMotion { Confetti().frame(width: 900, height: 700).allowsHitTesting(false) } }
                    .animation(.spring(duration: 0.6, bounce: 0.5), value: isNew)
                    .matchedGeometryEffect(id: section.id, in: places, properties: .position)
                    // Solid during the whole flight.
                    .transition(.identity)
                    .id(Self.rowID(section.id))
                    .zIndex(isNew ? 1 : 0)
            }
        }
        .zIndex(1)
    }

    /// From green over blue and purple to orange, however many there are.
    private func hue(_ index: Int) -> Double {
        (0.40 + 0.68 * Double(index) / Double(max(years.count, 6))).truncatingRemainder(dividingBy: 1)
    }
}

private struct DoneYear: View {
    let status: PeriodStatus
    let hue: Double
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 18))
            Text(String(status.period.year)).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
            Text(status.deleted > 0 ? "\(status.deleted.formatted()) deleted" : "Everything kept").font(.callout.weight(.medium))
            Spacer()
            StepMenu(status: status, model: model)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 7)
        .background(LinearGradient(colors: [color(hue), color(hue + 0.09)], startPoint: .leading, endPoint: .trailing), in: .rect(cornerRadius: 12))
        // The menu is light on every color.
        .environment(\.colorScheme, .dark)
        .help(status.detail)
    }

    private func color(_ hue: Double) -> Color {
        Color(hue: hue.truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 0.62)
    }
}

/// One burst from the middle that falls down and fades.
private struct Confetti: View {
    static let duration = 3.0
    private static let delay = 0.7
    @State private var start = Date.now

    private struct Piece {
        let angle = Double.random(in: -.pi * 0.95 ... -.pi * 0.05), speed = Double.random(in: 180...620)
        let hue = Double.random(in: 0...1), size = Double.random(in: 5...10), spin = Double.random(in: -9...9)
    }
    @State private var pieces = (0..<110).map { _ in Piece() }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                // It bursts when the year lands.
                let time = timeline.date.timeIntervalSince(start) - Self.delay
                guard time > 0 else { return }
                context.opacity = max(0, min(1, (Self.duration - Self.delay - time) / 0.8))
                for piece in pieces {
                    let slowed = (1 - exp(-1.8 * time)) / 1.8
                    var own = context
                    own.translateBy(x: size.width / 2 + cos(piece.angle) * piece.speed * slowed,
                                    y: size.height / 2 + sin(piece.angle) * piece.speed * slowed + 130 * time * time)
                    own.rotate(by: .radians(piece.spin * time))
                    own.fill(Path(CGRect(x: -piece.size / 2, y: -piece.size / 4, width: piece.size, height: piece.size / 2)),
                             with: .color(Color(hue: piece.hue, saturation: 0.8, brightness: 1)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
