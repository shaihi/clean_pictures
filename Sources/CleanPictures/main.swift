import CleanKit
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())

// Finder starts the app without arguments; macOS may add options that begin with a dash.
if arguments.first.map({ $0.hasPrefix("-") }) ?? true {
    CleanPicturesApp.main()
} else {
    Task.detached {
        let project = Project.current()
        guard arguments.first == "serve" else { exit(await CommandLineTool(project: project).run(arguments)) }
        // The review page without a window, for tests.
        do {
            let engine = Engine(library: project.library, dataDirectory: project.data)
            let address = try await LocalServer(engine: engine, page: project.reviewPage()).start()
            print("Serving on port \(address.port)")
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }
    dispatchMain()
}
