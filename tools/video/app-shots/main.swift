// Draws the real app window in every state the tutorial needs, with made-up numbers. Run by make.sh, which
// compiles this in place of the app's own main.swift. Photos, the data folder and the network are never touched.
import AppKit
import CleanKit
import SwiftUI

/// Buttons are only blue in the key window, and this one is never on screen.
final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

let total = 64, sendable = 62, suggested = 13, approved = 12

func year(_ number: Int, items: Int, change: (inout PeriodStatus) -> Void = { _ in }) -> YearSection {
    var status = PeriodStatus(period: Period(year: number))
    status.inLibrary = items
    status.new = items
    change(&status)
    return YearSection(year: status, months: [])
}

func done(_ number: Int, items: Int, deleted: Int) -> YearSection {
    year(number, items: items) { status in
        status.new = 0
        status.scanned = items + deleted; status.sendable = items + deleted
        status.toMark = items + deleted; status.marked = items + deleted
        status.markedDelete = deleted; status.reviewed = deleted; status.deleted = deleted
    }
}

func scanned(_ status: inout PeriodStatus) {
    status.new = 0; status.scanned = total; status.sendable = sendable; status.toCheck = sendable; status.toMark = sendable
}

func filtered(_ status: inout PeriodStatus) {
    scanned(&status)
    status.toCheck = 0; status.marked = sendable; status.markedDelete = suggested
}

@MainActor func render(to folder: URL) async throws {
    let empty = FileManager.default.temporaryDirectory.appendingPathComponent("app-shots-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: empty) }
    let model = AppModel(project: Project(root: empty, data: empty, isInstalled: false, trialFolder: empty))
    model.isLoading = false
    model.assistant = .claude

    let window = KeyWindow(contentRect: NSRect(x: -6000, y: 0, width: 960, height: 560),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = NSHostingView(rootView: LibraryView(model: model).frame(width: 960, height: 530).environment(\.controlActiveState, .key)
        .transaction { $0.animation = nil })
    window.orderBack(nil)

    func shoot(_ name: String, job: Job? = nil, run: FilterRun? = nil, _ change: (inout PeriodStatus) -> Void) async throws {
        model.job = job
        model.filterRun = run
        model.sections = [year(2026, items: total, change: change), done(2025, items: 1_331, deleted: 532),
                          done(2024, items: 935, deleted: 402), done(2023, items: 1_269, deleted: 516), done(2022, items: 804, deleted: 377)]
        try await Task.sleep(for: .milliseconds(250))
        guard let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    let period = Period(year: 2026)
    // The first picture comes before the window has drawn anything.
    for _ in 0..<3 { try await shoot("start") { _ in } }
    for step in 0...16 {
        let count = total * step / 16
        var job = Job(kind: .scan, period: period)
        (job.done, job.total) = (count, total)
        try await shoot(String(format: "scan-%02d", step), job: job) { $0.unfinished = max(1, count) }
    }
    try await shoot("scanned", scanned)
    let looking = FilterRun(period: period, assistant: .claude)
    for step in 0...8 {
        var run = looking
        run.step = .looking(done: sendable * step / 8, total: sendable)
        try await shoot(String(format: "look-%02d", step), run: run, scanned)
    }
    var waiting = looking
    waiting.step = .checking
    try await shoot("waiting", run: waiting, scanned)

    let said = ["Claude Opus is starting…", "Looking at the next photos", "Looking closer at 14", "Three shots of the same dog: keeping the sharpest one",
                "Saved 20 marks.", "Looking at the next photos", "Looking closer at 37", "The floor, filmed for four seconds",
                "Saved 20 marks.", "Looking at the next photos", "Same sunset twice: keeping the brighter one", "Saved 22 marks."]
    for step in 0..<said.count {
        let run = said[0...step].reduce(looking) { $0.adding($1) }
        let count = sendable * step / (said.count - 1)
        try await shoot(String(format: "filter-%02d", step), run: run) {
            scanned(&$0); $0.toCheck = 0; $0.marked = count
        }
    }
    try await shoot("filtered", filtered)
    let approvedState: (inout PeriodStatus) -> Void = {
        filtered(&$0); $0.reviewed = suggested; $0.chosen = 0; $0.approved = approved
    }
    try await shoot("approved", approvedState)
    try await shoot("deleting", job: Job(kind: .delete, period: period), approvedState)
    try await shoot("deleted") {
        filtered(&$0); $0.reviewed = suggested; $0.deleted = approved; $0.inLibrary = total - approved
    }
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
UserDefaults.standard.register(defaults: ["granularity": "years"])
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    do { try await render(to: folder); exit(0) } catch { print(error); exit(1) }
}
app.run()
