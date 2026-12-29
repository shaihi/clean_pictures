import Foundation

/// How to judge videos. The tile on the contact sheet squeezes four frames into the space of one photo, too small
/// to see who is in them, so every video to judge comes with the file that shows its frames larger.
enum VideoInstructions {
    static func videos(in items: [Item]) -> [Item] { items.filter { $0.kind == .video && BatchPlanner.needsJudging($0) } }

    static func text(for items: [Item], picture: (Item) -> String) -> String {
        let videos = videos(in: items)
        guard !videos.isEmpty else { return "" }
        return ([rules] + videos.map { "video \($0.id): \(picture($0))" }).joined(separator: "\n")
    }

    /// Its name in the folder of a batch.
    static func name(of video: Item) -> String { "video-\(video.id).jpg" }

    static func picture(of item: Item, store: YearStore) -> URL {
        let frames = store.framesSheet(item.id)
        return FileManager.default.fileExists(atPath: frames.path) ? frames : store.preview(item.id)
    }

    private static let rules = """
    VIDEO RULES
    - Read the file of every video listed below before judging it. The sheet is too small for videos. \
    It shows up to four moments; you cannot see what happens between them or hear the sound, so do not assume \
    that nothing happens.
    - "delete" as pointless_video: nobody is in it and nothing worth remembering is shown (floor, wall, street, \
    building, an object), it was started by accident, or it is too dark or blurry to make out anything.
    - Someone is in it, above all a child: keep. Short, shaky, far away, filmed from behind or a partly hidden face \
    is no reason to delete. Use "maybe" when the person can hardly be made out.
    - Several takes or clips of the same thing: keep the best and longest, mark the others "similar". \
    A video is never "similar" to a photo: it has movement and sound.
    """
}
