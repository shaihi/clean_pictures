import AppKit
import SwiftUI

/// The About window of macOS, with who made the app and where its code is.
struct AboutButton: View {
    static let repository = URL(string: "https://github.com/shaihi/clean_pictures")!

    var body: some View {
        Button("About Clean Pictures") {
            NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: Self.credits])
            NSApplication.shared.activate()
        }
    }

    static var credits: NSAttributedString {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.paragraphSpacing = 4
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: center]
        let text = NSMutableAttributedString(string: "Developed by Shai Haim\n", attributes: style)
        let address = (repository.host() ?? "") + repository.path()
        text.append(NSAttributedString(string: address, attributes: style.merging([.link: repository]) { $1 }))
        return text
    }
}
