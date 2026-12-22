import Hegel
import Testing

private enum Witness: Error { case threshold }

@Test(.hegel.seed(31).testCases(15).phases([.generate]))
func nestedThresholds() throws {
    var count = 0
    try property { tc in
        count += 1
        let threshold = try tc.draw(.integers(in: 1...32))
        let settings = Settings(testCases: 100,seed: .fixed(5))
        var values = [Int]()
        func test(_ tc: borrowing TestCase) throws {
            let x = try tc.draw(.integers(in: 0...100))
            values.append(x)
            if x >= threshold { throw Witness.threshold }
        }
        do {
            try property(settings:settings,test)
            Issue.record("Missing failure")
        } catch let failure as PropertyFailure {
            #expect(values.last == threshold)
            values.removeAll()
            #expect(throws: PropertyFailure.self) {
                try property(settings:settings,reproducing:[failure.blob],test)
            }
            #expect(values == [threshold])
        }
    }
    #expect(count == 15)
}

@Test(.hegel.seed(7).testCases(100))
func capturesExpectations() throws {
    var last = 0
    do {
        try property { tc in
            last = try tc.draw(.integers(in: 0...255))
            #expect(last < 12)
        }
        Issue.record("Missing expectation failure")
    } catch let failure as PropertyFailure {
        #expect(last == 12)
        #expect(!failure.blob.isEmpty)
    }
}

@Test func filterHealthCheck() throws {
    for suppress in [false,true] {
        let settings = Settings(testCases: 10,seed: .fixed(1),
                                suppressedHealthChecks: suppress ? [.filterTooMuch] : [])
        do {
            try property(settings:settings) { tc in
                let n = try tc.draw(.integers(in: 1...1))
                try tc.assume(n.isMultiple(of:2))
            }
            Issue.record("No example was valid")
        } catch let e as RunError {
            #expect(e.kind == (suppress ? .unsatisfiable : .failedHealthCheck(.filterTooMuch)))
        }
    }
}
