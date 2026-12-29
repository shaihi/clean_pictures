import CleanKit
import SwiftUI

/// What the assistant is doing, along the bottom of the window: the newest line, and all of them when opened.
struct FilterPanel: View {
    let run: FilterRun
    @ObservedObject var model: AppModel
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { isOpen.toggle() } label: {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 14)
                }
                .buttonStyle(.borderless).disabled(run.lines.isEmpty)
                .help(isOpen ? "Less" : "More").accessibilityLabel(isOpen ? "Less" : "More")
                Text(run.period.title).fontWeight(.semibold)
                Text(summary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                Spacer()
                if run.isRunning, run.step == .checking {
                    Button("Review hidden") { model.openCheck() }.buttonStyle(.borderedProminent)
                }
                if run.isRunning {
                    Button(run.isStopping ? "Stopping…" : "Stop") { model.stopFilter() }.disabled(run.isStopping)
                        .help("What is finished is kept")
                } else {
                    Button { model.dismissFilter() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).help("Close").accessibilityLabel("Close")
                }
            }
            if isOpen {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(run.lines) { Text($0.text).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    .font(.callout).textSelection(.enabled)
                }
                // Stays at the newest line until the user scrolls up.
                .defaultScrollAnchor(.bottom)
                .frame(height: 140)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(.background.secondary)
        .overlay(alignment: .top) { Divider() }
    }

    private var summary: String {
        guard run.isRunning else { return run.lines.last?.text ?? "Done" }
        return switch run.step {
        case .looking: "Looking for nudity on this Mac. Nothing is sent."
        case .checking: "Waiting for you. Nothing is sent before that."
        case .marking: run.lines.last?.text ?? "\(run.assistant.title) is starting…"
        }
    }
}
