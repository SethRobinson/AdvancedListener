import XCTest
@testable import AdvancedListener

final class ServerSentEventParserTests: XCTestCase {
    func testParsesOutputTextDelta() {
        let parser = ServerSentEventParser()
        let events = parser.feed(line: #"data: {"type":"response.output_text.delta","delta":"hello"}"#)
        XCTAssertEqual(events, [.delta("hello")])
    }

    func testParsesDone() {
        let parser = ServerSentEventParser()
        XCTAssertEqual(parser.feed(line: "data: [DONE]"), [.done])
    }
}
