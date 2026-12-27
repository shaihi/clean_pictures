import CleanKit
import SwiftUI

struct CleanPicturesApp: App {
    @StateObject private var model = AppModel(project: .current())

    var body: some Scene {
        Window("Clean Pictures", id: "main") {
            YearList(model: model).frame(minWidth: 780, minHeight: 420)
        }
    }
}

private struct YearList: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let problem = model.problem { Banner(text: problem, color: .orange) }
            if let job = model.job { JobBanner(job: job) }
            List(model.years.reversed()) { status in YearRow(status: status, model: model) }
        }
        .toolbar { Button("Reload") { Task { await model.reloadLibrary() } } }
        .task { await model.start() }
    }
}

private struct Banner: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).textSelection(.enabled).padding(10)
            .frame(maxWidth: .infinity, alignment: .leading).background(color.opacity(0.2))
    }
}

private struct JobBanner: View {
    let job: Job
    var body: some View {
        if job.running {
            HStack {
                Text("\(job.year): \(job.step)")
                if job.total > 0 {
                    ProgressView(value: Double(job.done), total: Double(job.total))
                    Text("\(job.done) of \(job.total)").monospacedDigit()
                } else {
                    ProgressView().controlSize(.small)
                    Spacer()
                }
            }
            .padding(10).background(Color.accentColor.opacity(0.12))
        } else if let message = job.message {
            Banner(text: "\(job.year): \(message)", color: .gray)
        }
    }
}

private struct YearRow: View {
    let status: YearStatus
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(String(status.year)).font(.title3.bold())
                Text(summary).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(status.scanned == 0 ? "Scan" : "Scan again") { Task { await model.scan(status.year) } }
                .disabled(model.isBusy)
            Button(status.marked > 0 && !status.isFiltered ? "Resume" : "Filter with Opus") {
                Task { await model.filter(status.year) }
            }
            .disabled(status.toMark == 0 || status.isFiltered)
            Button("Review") { model.review(status.year) }
                .disabled(status.markedDelete + status.markedMaybe == 0)
            Button("Delete approved", role: .destructive) { Task { await model.delete(status.year) } }
                .disabled(status.approved == 0 || model.isBusy)
        }
        .padding(.vertical, 5)
    }

    private var summary: String {
        var parts = [status.inLibrary.map { "\($0) items" } ?? "\(status.scanned) items"]
        if status.scanned > 0 { parts.append("\(status.marked) of \(status.toMark) marked") }
        if status.markedDelete > 0 { parts.append("\(status.markedDelete) to delete") }
        if status.markedMaybe > 0 { parts.append("\(status.markedMaybe) maybe") }
        if status.reviewed > 0 { parts.append("\(status.reviewed) reviewed") }
        if status.approved > 0 { parts.append("\(status.approved) approved") }
        if status.deleted > 0 { parts.append("\(status.deleted) deleted") }
        return parts.joined(separator: " · ")
    }
}
