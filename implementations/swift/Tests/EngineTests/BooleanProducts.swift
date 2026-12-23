import Foundation
import Testing
@testable import Conformance

@Test func repeatedBooleanTupleSpans() throws {
    struct Answer: Decodable {
        struct Event: Decodable { let draws: [[[Bool]]] }
        let trace: [Event]
    }
    // One pair starts with a plain Boolean, the other with a weighted
    // 0.5 flag. The span label is the same even with different endpoints.
    let request = """
    {"seed":1,"budget":12,"program":{"kind":"tuple","parts":[
        {"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"weighted","p":0.0}]},
        {"kind":"tuple","parts":[{"kind":"weighted","p":0.5},{"kind":"weighted","p":1.0}]}
    ]}}
    """
    let response = try Harness().response(to: request)
    let history = try JSONDecoder().decode(Answer.self, from: Data(response.utf8)).trace
    try #require(history.count == 12)
    #expect(history[9].draws == [[[false, false], [true, true]]])
    #expect(history[10].draws == [[[false, false], [false, true]]])
    #expect(history[11].draws == history[10].draws)
}
