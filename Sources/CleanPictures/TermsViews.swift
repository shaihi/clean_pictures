import CleanKit
import SwiftUI

/// Shows the terms of use until the user agrees, and the app after that. Nothing starts before.
struct TermsGate<Content: View>: View {
    @AppStorage(Terms.agreedKey) private var agreed = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        if agreed >= Terms.version {
            content()
        } else {
            VStack(spacing: 0) {
                TermsText()
                Divider()
                HStack {
                    Button("Quit") { NSApplication.shared.terminate(nil) }.keyboardShortcut(.cancelAction)
                    Spacer()
                    // Not the default button, so that Enter does not agree by accident.
                    Button("I Agree") { agreed = Terms.version }.buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
                .padding(16)
            }
        }
    }
}

struct TermsText: View {
    private static let terms = Bundle.main.url(forResource: "TERMS", withExtension: "md")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        .map(Terms.init)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Terms of Use").font(.largeTitle.bold())
                if let terms = Self.terms {
                    ForEach(terms.blocks) { block in
                        Text(block.text)
                            .font(block.isHeading ? .headline : .body)
                            .padding(.top, block.isHeading ? 8 : 0)
                            .accessibilityAddTraits(block.isHeading ? .isHeader : [])
                    }
                } else {
                    Text("You use Clean Pictures at your own risk. The full terms are missing from this copy: see TERMS.md in the project.")
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(28)
        }
    }
}

/// In the Help menu, to read the terms again.
struct TermsButton: View {
    static let window = "terms"
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("Terms of Use") { openWindow(id: Self.window) } }
}
