import Testing
@testable import Aufheben

private enum Bug: Error { case threshold }

@Test func thresholds() throws {
    let outer = try check(.init(seed: 42,budget: 48)) { outer in
        let limit = try outer.integer(1...100)
        func property(_ tc: Draws) throws {
            if try tc.integer(0...256) >= limit { throw Bug.threshold }
        }
        let failure = try #require(try check(.init(seed: 123),property))
        var replayed = [Event]()
        let again = try check(.init(seed: 0,reproduce: failure.blob),observe: { replayed.append($0) },property)
        #expect(again?.blob == failure.blob)
        #expect(replayed.count == 1)
        #expect(replayed.first?.nodes == [.integer(limit,0...256)])
    }
    #expect(outer == nil)
}

@Test func malformedAndWrongType() throws {
    for blob in ["","!!","AQ==",Tape.encode([.boolean(true)]),Tape.encode([.integer(-1)])] {
        #expect(throws: EngineError.invalidTape) {
            try check(.init(seed: 0,reproduce: blob)) { tc in _ = try tc.integer(0...10) }
        }
    }
}

@Test func tapeRoundtrip() throws {
    let edges: [Value] = [.integer(.min),.integer(-129),.integer(-128),.integer(0),
                          .boolean(true),.integer(127),.integer(128),.integer(.max)]
    #expect(try Tape.decode(Tape.encode(edges)) == edges)
}

@Test func coarseAcceptance() throws {
    var attempts = [Event]()
    _ = try check(.init(seed: 1,budget: 1),observe: { attempts.append($0) }) { tc in
        if try tc.integer(0...2) <= 1 { throw Bug.threshold }
    }
    #expect(attempts.filter { $0.phase == .shrink }.map(\.accepted) == [false,false])
    #expect(attempts.last?.nodes == [.integer(0,0...2)])
}

@Test func reflectedNeighbor() throws {
    var history = [Int128]()
    _ = try check(.init(seed: 52,budget: 1)) { tc in
        let n = try tc.integer(-170 ... -1)
        history.append(n)
        try tc.assume(n%5 == 0)
        if n <= -26 { throw Bug.threshold }
    }
    try #require(history.count >= 44)
    #expect(Array(history[41...43]) == [-35,-34,-3])
    #expect(history.last == -30)
}

@Test func rejection() throws {
    for suppress in [true,false] {
        var calls = 0
        #expect(throws: suppress ? EngineError.unsatisfiable : EngineError.filterTooMuch) {
            try check(.init(seed: 1,budget: 10,suppressFilter: suppress)) { tc in
                calls += 1
                try tc.assume(tc.integer(1...1) == 0)
            }
        }
        #expect(calls == (suppress ? 459 : 50))
    }
}

@Test func compatibleSpans() throws {
    var history = [[Int128]]()
    _ = try check(.init(seed: 6672676797920625857,budget: 11)) { tc in
        let a = try tc.integer(-9...9), b = try tc.integer(-9...9)
        history.append([4*a+2,3*b+7])
    }
    #expect(history.last == [-22,-11])
}

@Test func extensionIsOnlyForMutations() throws {
    var last = [Int128]()
    func counted(_ tc: Draws) throws {
        let n = try tc.integer(0...2)
        last = [n]
        for _ in 0..<Int(n) { last.append(try tc.integer(0...2)) }
    }
    _ = try check(.init(seed: 4,budget: 11),counted)
    #expect(last == [2,2,1])
    let short = Tape.encode([.integer(2),.integer(2)])
    #expect(throws: EngineError.invalidTape) {
        try check(.init(seed: 4,reproduce: short),counted)
    }
}
