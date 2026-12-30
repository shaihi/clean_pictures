import CleanKit
import SwiftUI

/// A message across the top of the window that stays until it is closed.
struct Banner<Action: View>: View {
    let icon: String
    let color: Color
    let text: String
    let close: () -> Void
    @ViewBuilder var action: () -> Action

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            action()
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Close").accessibilityLabel("Close")
        }
        .bannerFrame(color)
    }
}

extension Banner where Action == EmptyView {
    init(icon: String, color: Color, text: String, close: @escaping () -> Void) {
        self.init(icon: icon, color: color, text: text, close: close) { EmptyView() }
    }
}

struct JobBanner: View {
    let job: Job
    let close: () -> Void

    var body: some View {
        if job.running {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(job.kind == .scan ? "Scanning" : "Deleting from") \(job.period.title)").fontWeight(.semibold)
                    Text(job.kind == .scan ? job.step : "macOS asks you to confirm").foregroundStyle(.secondary)
                    Spacer()
                    if job.total > 0 {
                        Text("\(job.done.formatted()) of \(job.total.formatted())").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                if job.total > 0 {
                    ProgressView(value: Double(job.done), total: Double(job.total))
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            .bannerFrame(.accentColor)
        } else if let message = job.message {
            Banner(icon: "info.circle.fill", color: .accentColor, text: "\(job.period.title): \(message)", close: close)
        }
    }
}

extension View {
    func bannerFrame(_ color: Color) -> some View {
        padding(.horizontal, 20).padding(.vertical, 10)
            .background(color.opacity(0.13))
            .overlay(alignment: .bottom) { Divider() }
    }
}
