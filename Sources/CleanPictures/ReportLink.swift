import CleanKit
import SwiftUI

/// Opens the form for a problem on GitHub, with what the app knows filled in.
struct ReportLink: View {
    var title = "Report a Problem"
    @ObservedObject var model: AppModel
    /// The message this is about.
    var problem: AppModel.Problem?

    var body: some View {
        Link(destination: report.address) { Label(title, systemImage: "exclamationmark.bubble") }
            .help("Opens a form on GitHub, where everyone can read reports. You can change it before you send it. No photos or descriptions of them are filled in.")
    }

    private var report: ProblemReport {
        ProblemReport(step: problem?.step, message: problem?.text, versions: ProblemReport.versions(app: Updates.version),
                      model: model.assistant.title)
    }
}
