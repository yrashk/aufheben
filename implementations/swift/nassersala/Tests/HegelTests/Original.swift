import Testing
@testable import Hegel


struct User: Equatable {
    var id: Int64
    var age: Int
    var active: Bool
}

// Two witnesses for one type, no conformance clash — the point of the design.
let anyUser = zip(
    .int(in: 0...Int64.max),
    .int(in: 0...120),
    .bool
).map(User.init)

let adult = zip(
    .int(in: 0...Int64.max),
    .int(in: 18...65),
    .bool(probability: 0.9)
).map(User.init)

@Suite struct GenTests {
    @Test func integersRespectBounds() throws {
        try forAll(.int(in: -5...5)) { n in
            #expect((-5...5).contains(n))
        }
    }

    @Test func composedGeneratorsRespectInvariants() throws {
        try forAll(adult) { user in
            #expect(user.age >= 18 && user.age <= 65)
        }
    }

    @Test func filterRejectsWithoutFailing() throws {
        try forAll(Gen<Int64>.int(in: 0...100).filter { $0 % 2 == 0 }) { n in
            #expect(n % 2 == 0)
        }
    }

    /// Sanity-check the failure path: this property is false and must
    /// produce a shrunk counterexample, not a pass.
    @Test func failingPropertyIsReported() {
        #expect(throws: PropertyFailure.self) {
            try forAll(.int(in: 0...1000), database: "") { n in
                if n >= 10 { throw HegelError.internalError("n >= 10") }
            }
        }
    }

    /// Shrinker integration, end to end: "n >= 10 fails" must shrink to
    /// exactly 10, asserted by REPLAYING the reproduce blob (not by
    /// trusting the last observed case). Guards against vacuous
    /// self-bootstrap passes — this cannot succeed unless generation,
    /// failure reporting, shrinking, blob production, and replay all ran.
    @Test func knownCounterexampleShrinksToMinimum() throws {
        let gen = Gen<Int64>.int(in: 0...1000)
        do {
            try forAll(gen, database: "") { n in
                if n >= 10 { throw HegelError.internalError("n >= 10") }
            }
            Issue.record("property should have failed")
        } catch let failure as PropertyFailure {
            #expect(failure.failures.count == 1)
            let blob = try #require(failure.failures.first?.reproduceBlob)
            #expect(try replay(gen, blob: blob) == 10)
            // The runner already replayed it for display:
            #expect(failure.failures.first?.counterexample == "10")
        }
    }
}
