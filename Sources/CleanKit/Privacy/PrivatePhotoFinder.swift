import Foundation

/// Looks for private photos and videos, on this Mac only. Finished work is saved, so stopping loses little.
public struct PrivatePhotoFinder: Sendable {
    /// Judges the pictures of one item.
    typealias Look = @Sendable ([URL]) async throws -> PrivacyRecord.Finding

    private static let parallelLooks = 3
    private static let saveEvery = 30

    private let check: PrivacyCheck
    private let isBasic: Bool
    private let look: Look

    public init(check: PrivacyCheck) {
        // Decided once. If the model goes away during the work, that fails instead of quietly finding less.
        let usesModel = PrivatePicture.usesModel
        self.init(check: check, isBasic: !usesModel) { try await PrivatePicture.look(at: $0, usesModel: usesModel) }
    }

    init(check: PrivacyCheck, isBasic: Bool = false, look: @escaping Look) {
        self.check = check
        self.isBasic = isBasic
        self.look = look
    }

    public func run(progress: @escaping @Sendable (_ done: Int, _ total: Int) async -> Void) async throws {
        let items = try check.unseen()
        guard !items.isEmpty else { return }
        await progress(0, items.count)
        var unsaved: [Int: PrivacyRecord.Finding] = [:]
        // Also when it is stopped or fails.
        defer { try? check.save(unsaved, isBasic: isBasic) }
        try await withThrowingTaskGroup(of: (Int, PrivacyRecord.Finding).self) { group in
            var waiting = items.makeIterator()
            func addNext() {
                guard let item = waiting.next() else { return }
                let pictures = pictures(of: item)
                group.addTask(executorPreference: BlockingExecutor.shared) {
                    try Task.checkCancellation()
                    return (item.id, try await look(pictures))
                }
            }
            for _ in 0..<Self.parallelLooks { addNext() }
            var done = 0
            while let (id, finding) = try await group.next() {
                // An answer that was cut off by stopping says nothing about the picture.
                try Task.checkCancellation()
                unsaved[id] = finding
                done += 1
                if unsaved.count >= Self.saveEvery {
                    try check.save(unsaved, isBasic: isBasic)
                    unsaved = [:]
                }
                await progress(done, items.count)
                addNext()
            }
        }
    }

    /// A video is judged by its frames too.
    private func pictures(of item: Item) -> [URL] {
        let frames = check.store.framesSheet(item.id)
        return [check.store.preview(item.id)] + (FileManager.default.fileExists(atPath: frames.path) ? [frames] : [])
    }
}
