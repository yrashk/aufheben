import Foundation
import Testing
@testable import Conformance

@Test func replayBeyondReducerWidth() throws {
    struct Answer: Decodable {
        struct Event: Decodable { let phase, verdict: String; let draws: [[String]] }
        let event: Event
    }
    let harness = Harness()
    let recorded = "1361129467683753853853498429727072845838" // 2^130 + 14
    let below = "1361129467683753853853498429727072845837"
    func request(upper: String, threshold: String) -> String {
        """
        {"op":"replay","blob":"AXicY2QAAi5BIMHHgApYAANpAC8=",
         "program":{"kind":"integer","lo":0,"hi":["integer","\(upper)"],
         "fail_at":["integer","\(threshold)"],"fail_through":["integer","\(threshold)"]}}
        """
    }
    for (threshold,verdict) in [(recorded,"fail"),(below,"pass")] {
        let response = try harness.response(to: request(upper:recorded, threshold:threshold))
        let event = try JSONDecoder().decode(Answer.self, from: Data(response.utf8)).event
        #expect(event.phase == "final")
        #expect(event.verdict == verdict)
        #expect(event.draws == [["integer",recorded]])
    }
    #expect(throws: (any Error).self) {
        try harness.response(to: request(upper:below, threshold:below))
    }
}
