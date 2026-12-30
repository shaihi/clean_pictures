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

/// Room for deleted items of usual sizes: about one in twenty is a video.
func space(_ deleted: Int) -> SavedSpace {
    let videos = deleted / 20
    return SavedSpace(photos: Int64(deleted - videos) * 2_900_000, videos: Int64(videos) * 61_000_000)
}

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
        status.saved = space(deleted)
    }
}

func scanned(_ status: inout PeriodStatus) {
    status.new = 0; status.scanned = total; status.sendable = sendable; status.toCheck = sendable; status.toMark = sendable
}

func filtered(_ status: inout PeriodStatus) {
    scanned(&status)
    status.toCheck = 0; status.marked = sendable; status.markedDelete = suggested
}

/// How far a period of the README pictures is.
enum Progress { case untouched, scanned, filtering, reviewing, approved, done }

func period(_ period: Period, items: Int, _ progress: Progress) -> PeriodStatus {
    var status = PeriodStatus(period: period)
    status.inLibrary = items
    guard progress != .untouched else { status.new = items; return status }
    let deletable = items * 2 / 5
    status.scanned = items; status.sendable = items; status.toMark = items
    guard progress != .scanned else { status.toCheck = items; return status }
    status.marked = progress == .filtering ? items * 2 / 5 : items
    guard progress != .filtering else { return status }
    status.markedDelete = deletable
    status.reviewed = progress == .reviewing ? deletable / 3 : deletable
    if progress == .approved { status.approved = deletable }
    if progress == .done { status.deleted = deletable; status.inLibrary = items - deletable; status.saved = space(deletable) }
    return status
}

/// A library with a year or month in every state.
let library: [YearSection] = {
    let states: [Progress] = [.done, .approved, .reviewing, .filtering, .scanned, .untouched]
    let years: [(Int, Int, Progress)] = [(2026, 287, .scanned), (2025, 1_331, .approved), (2024, 935, .reviewing), (2023, 1_269, .filtering),
                                         (2022, 309, .untouched), (2021, 1_290, .done), (2020, 804, .done), (2019, 640, .done)]
    return years.map { number, items, progress in
        let months = (1...12).map { month in
            period(Period(year: number, month: month), items: items / 12 + month * 7 % 11, number == 2026 ? states[(month - 1) % 6] : progress)
        }
        return YearSection(year: period(Period(year: number), items: items, progress), months: months)
    }
}()

/// By month: a year with most of its months finished, above the years that are.
let monthly: [YearSection] = {
    let open: [Int: Progress] = [9: .approved, 10: .reviewing, 11: .filtering, 12: .untouched]
    return [(2026, 1_290), (2025, 1_331), (2024, 935), (2023, 1_269), (2022, 804), (2021, 640)].map { number, items in
        let months = (1...12).map { month in
            period(Period(year: number, month: month), items: items / 12 + month * 17 % 31, number == 2026 ? open[month] ?? .done : .done)
        }
        var year = PeriodStatus(period: Period(year: number))
        for month in months {
            year.inLibrary = (year.inLibrary ?? 0) + (month.inLibrary ?? 0)
            year.new += month.new; year.scanned += month.scanned; year.sendable += month.sendable; year.toMark += month.toMark
            year.marked += month.marked; year.markedDelete += month.markedDelete; year.reviewed += month.reviewed
            year.approved += month.approved; year.deleted += month.deleted; year.saved = year.saved + month.saved
        }
        return YearSection(year: year, months: months)
    }
}()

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
    /// Goes before the settings of this Mac and is never saved.
    func show(_ granularity: Granularity) {
        UserDefaults.standard.setVolatileDomain(["granularity": granularity.rawValue], forName: UserDefaults.argumentDomain)
    }
    func hosted(width: CGFloat, height: CGFloat) -> NSView {
        NSHostingView(rootView: LibraryView(model: model).frame(width: width, height: height).environment(\.controlActiveState, .key)
            .transaction { $0.animation = nil })
    }
    show(.years)
    window.contentView = hosted(width: 960, height: 530)
    window.orderBack(nil)

    func picture() -> NSBitmapImageRep? {
        guard let view = window.contentView else { return nil }
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    func write(_ picture: NSBitmapImageRep?, _ name: String) throws {
        guard let data = picture?.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: folder.appendingPathComponent("\(name).png"))
    }

    func save(_ name: String) async throws {
        try await Task.sleep(for: .milliseconds(250))
        try write(picture(), name)
    }

    func set(job: Job? = nil, run: FilterRun? = nil, _ change: (inout PeriodStatus) -> Void) {
        model.job = job
        model.filterRun = run
        model.sections = [year(2026, items: total, change: change), done(2025, items: 1_331, deleted: 532),
                          done(2024, items: 935, deleted: 402), done(2023, items: 1_269, deleted: 516), done(2022, items: 804, deleted: 377)]
    }

    func shoot(_ name: String, job: Job? = nil, run: FilterRun? = nil, _ change: (inout PeriodStatus) -> Void) async throws {
        set(job: job, run: run, change)
        try await save(name)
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
    // The year flies to the others, 30 pictures a second. Written afterwards, because that takes longer than a frame.
    set { filtered(&$0); $0.reviewed = suggested; $0.deleted = approved; $0.inLibrary = total - approved; $0.saved = space(approved) }
    let clock = ContinuousClock(), start = clock.now
    var flight: [NSBitmapImageRep?] = []
    for frame in 1...102 {
        try await clock.sleep(until: start + .seconds(Double(frame) / 30))
        flight.append(picture())
    }
    print("Flight: \(flight.count) pictures in \(clock.now - start)")
    for (frame, picture) in flight.enumerated() { try write(picture, String(format: "flight-%03d", frame)) }
    try await save("deleted")

    // The same window by month, for the end of the tutorial and the promo.
    model.sections = monthly
    show(.months)
    window.contentView = hosted(width: 960, height: 530)
    for _ in 0..<3 { try await save("by-month") }

    // The Settings window, for the end of the tutorial.
    let settings = NSHostingView(rootView: CandidateSettings(model: model).environment(\.controlActiveState, .key))
    window.contentView = settings
    window.setContentSize(settings.fittingSize)
    for _ in 0..<3 { try await save("settings") }

    // The pictures in the README.
    (model.job, model.filterRun) = (nil, nil)
    for granularity in Granularity.allCases {
        show(granularity)
        model.sections = granularity == .months ? monthly : library
        window.contentView = hosted(width: 860, height: 640)
        window.setContentSize(NSSize(width: 860, height: 640))
        for _ in 0..<3 { try await save(granularity.rawValue) }
    }
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    do { try await render(to: folder); exit(0) } catch { print(error); exit(1) }
}
app.run()
