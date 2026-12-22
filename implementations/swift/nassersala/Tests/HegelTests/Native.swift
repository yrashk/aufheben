import Hegel
import Testing

private enum Witness: Error { case threshold }

@Test func nestedThresholds() throws {
    try forAll(Gen<Int>.int(in: 1...32),testCases: 20,seed: 41) { threshold in
        let gen = Gen<Int>.int(in: 0...100)
        do {
            try forAll(gen,seed: 6) { n in
                if n >= threshold { throw Witness.threshold }
            }
            Issue.record("Missing failure")
        } catch let failure as PropertyFailure {
            let blob = try #require(failure.failures.first?.reproduceBlob)
            #expect(try replay(gen,blob:blob) == threshold)
            #expect(throws: (any Error).self) { try replay(Gen<Bool>.bool,blob:blob) }
        }
    }
}
