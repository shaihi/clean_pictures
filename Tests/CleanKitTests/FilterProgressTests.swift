import XCTest
@testable import CleanKit

final class FilterProgressTests: XCTestCase {
    private func answer(_ text: String, asParts: Bool = false) throws -> String {
        let content: Any = asParts ? [["type": "text", "text": text]] : text
        let event: [String: Any] = ["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "content": content]]]]
        return String(decoding: try JSONSerialization.data(withJSONObject: event), as: UTF8.self)
    }

    func testShowsHowFarItIsOnce() throws {
        var progress = FilterProgress()
        let text = "Saved 15 marks.\n\n2015: 15 of 445 marked, 29 batches left.\nSHEET: /x.jpg"
        XCTAssertEqual(progress.line(for: try answer(text)), "2015: 15 of 445 marked, 29 batches left.")
        XCTAssertNil(progress.line(for: try answer(text)))
        XCTAssertEqual(progress.line(for: try answer("March 2015: 30 of 445 marked, 28 batches left.", asParts: true)),
                       "March 2015: 30 of 445 marked, 28 batches left.")
    }

    func testDoesNotEndInSilence() throws {
        var progress = FilterProgress()
        XCTAssert(try XCTUnwrap(progress.lastLine()).contains("press Resume"))
        _ = progress.line(for: try answer("DONE. All 3 items of 2015 are marked."))
        XCTAssert(try XCTUnwrap(progress.lastLine()).contains("press Review"))
    }

    func testSaysNothingAboutTheRest() throws {
        var progress = FilterProgress()
        for event in ["", "not JSON", #"{"type":"system","subtype":"init"}"#, #"{"type":"assistant","message":{"content":[{"type":"text","text":"Hm"}]}}"#,
                      #"{"type":"user","message":{"content":[{"type":"tool_result","content":[{"type":"image","source":{}}]}]}}"#] {
            XCTAssertNil(progress.line(for: event), event)
        }
    }

    func testSaysTheClosingMessageOnce() throws {
        var progress = FilterProgress(isDetailed: true)
        _ = progress.line(for: #"{"type":"assistant","message":{"content":[{"type":"text","text":"I marked some."}]}}"#)
        let end = try XCTUnwrap(progress.line(for: #"{"type":"result","is_error":false,"result":"I marked some."}"#))
        XCTAssertFalse(end.contains("I marked some."))
        XCTAssert(end.contains("press Resume"), end)
    }

    func testTellsMoreInTheApp() throws {
        var progress = FilterProgress(isDetailed: true)
        XCTAssertEqual(progress.line(for: try answer("Saved 2 marks: 1 keep, 1 delete, 0 maybe.\n\n2015: 2 of 9 marked, 1 batch left.")),
                       "Saved 2 marks: 1 keep, 1 delete, 0 maybe.\n2015: 2 of 9 marked, 1 batch left.")
        XCTAssertEqual(progress.line(for: try answer("Nothing was saved. Fix this and send it again:\nItem 3")), "Nothing was saved. Fix this and send it again:")
        func event(_ part: String) -> String { #"{"type":"assistant","message":{"content":["# + part + "]}}" }
        XCTAssertEqual(progress.line(for: event(#"{"type":"text","text":"The faces are close."}"#)), "The faces are close.")
        XCTAssertEqual(progress.line(for: event(#"{"type":"tool_use","name":"Read","input":{"file_path":"/a/sheet-1-20.jpg"}}"#)), "Looking at the next photos")
        XCTAssertEqual(progress.line(for: event(#"{"type":"tool_use","name":"Read","input":{"file_path":"/a/812.jpg"}}"#)), "Looking closer at 812")
        XCTAssertNil(progress.line(for: event(#"{"type":"tool_use","name":"Read","input":{"file_path":"/a/README.md"}}"#)))
        XCTAssertNil(progress.line(for: event(#"{"type":"tool_use","name":"Bash","input":{"command":"./clean next 2015"}}"#)))
        XCTAssertNil(progress.line(for: event(#"{"type":"thinking","thinking":"Hm"}"#)))
    }

    func testTellsAFinishedSessionFromOneThatStopped() throws {
        let end = #"{"type":"result","is_error":false,"result":"Marked it all."}"#
        var stopped = FilterProgress(), finished = FilterProgress()
        XCTAssert(try XCTUnwrap(stopped.line(for: end)).contains("press Resume"))
        XCTAssertEqual(finished.line(for: try answer("Saved.\n\nDONE. All 445 items of 2015 are marked.")),
                       "DONE. All 445 items of 2015 are marked.")
        XCTAssert(try XCTUnwrap(finished.line(for: end)).contains("press Review"))
        XCTAssertNil(finished.lastLine())
        let failed = #"{"type":"result","is_error":true,"result":"You've hit your limit"}"#
        let line = try XCTUnwrap(finished.line(for: failed))
        XCTAssert(line.contains("hit your limit") && line.contains("press Resume"))
    }
}
