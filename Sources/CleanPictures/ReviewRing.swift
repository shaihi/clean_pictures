import CleanKit
import SwiftUI

/// Opens the review and shows how far it is. The color goes from orange over yellow to green, to invite finishing it.
struct ReviewRing: View {
    let status: PeriodStatus
    let open: () -> Void
    @Environment(\.controlSize) private var controlSize
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        let isSmall = controlSize == .small
        let size: CGFloat = isSmall ? 26 : 38, line: CGFloat = isSmall ? 2.5 : 3.5
        Button(action: open) {
            HStack(spacing: isSmall ? 6 : 8) {
                ZStack {
                    Circle().fill(color.opacity(isHovered ? 0.34 : 0.18))
                    Circle().strokeBorder(color.opacity(0.35), lineWidth: line)
                    Circle().inset(by: line / 2).trim(from: 0, to: status.reviewShare).rotation(.degrees(-90))
                        .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    Image(systemName: "magnifyingglass").font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(color)
                }
                .frame(width: size, height: size)
                Text("\(status.reviewPercent)%").font(.system(size: isSmall ? 12 : 15, weight: .semibold, design: .rounded)).monospacedDigit()
                    // The rings of the years stay in one line.
                    .frame(minWidth: isSmall ? nil : 36, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Review: \(status.headline)")
        .accessibilityLabel("Review")
        .accessibilityValue("\(status.reviewPercent)% reviewed, \(status.headline)")
    }

    /// Darker on a light window, where yellow is hard to see.
    private var color: Color {
        Color(hue: 0.06 + 0.30 * status.reviewShare, saturation: 0.85, brightness: colorScheme == .dark ? 0.95 : 0.70)
    }
}
