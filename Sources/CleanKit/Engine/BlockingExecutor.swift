import Foundation

/// Runs tasks that wait for Vision on threads of their own.
///
/// Swift has only about one thread per core for all tasks. When every one of them waits for Vision, which needs such a
/// thread to finish, the scan hangs. That happened every time on a Mac with three cores.
final class BlockingExecutor: TaskExecutor {
    static let shared = BlockingExecutor()
    private let queue = DispatchQueue(label: "CleanKit.Vision", qos: .utility, attributes: .concurrent)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
