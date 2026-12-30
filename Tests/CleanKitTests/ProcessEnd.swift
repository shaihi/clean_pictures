import Foundation

/// Whether a process is gone within 2 seconds. macOS still lists one that ended until its parent, or launchd, has cleaned it up.
func hasEnded(_ process: Int32) -> Bool {
    let limit = Date(timeIntervalSinceNow: 2)
    while kill(process, 0) == 0 {
        guard Date() < limit else { return false }
        usleep(20_000)
    }
    return true
}
