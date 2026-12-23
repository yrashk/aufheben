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

@Test func countedMinimaAndReplay() throws {
    for minimum in 0...10 {
        var last = [Int128]()
        let target = Int128(minimum)
        func property(_ tc: Draws) throws {
            last = try tc.countedIntegers(upTo: 10,sized: true)
            if last[0] >= target { throw Bug.threshold }
        }
        var events = [Event]()
        let found = try #require(try check(.init(seed: 1,budget: 128),
            observe: { events.append($0) }, property))
        #expect(last == [target] + Array(repeating: 0,count: minimum))
        #expect(events.last?.phase == .final)
        #expect(events.filter { $0.phase == .unreported }.count == 5)
        #expect(events.contains { $0.verdict == .interrupted })
        let replay = Options(seed: 0,reproduce: found.blob)
        #expect(try check(replay,property)?.blob == found.blob)
        #expect(try check(replay) { tc in
            _ = try tc.countedIntegers(upTo: 10,sized: true)
        } == nil)
    }
}

@Test func retainsUnitReading() throws {
    for seed in [UInt64(38),275] {
        let trip = try check(.init(seed: seed,budget: 1)) { tc in
            let packet = try tc.countedIntegers(upTo: 10)
            if packet.dropFirst().reduce(0, +) > 0 { throw Bug.threshold }
        }
        #expect(trip?.blob == "AXicY2IAAi5GIMEIpQABDgAb")
    }
}

@Test func emptyTotalStillFails() throws {
    let trip = try check(.init(seed: 275,budget: 1)) { tc in
        let packet = try tc.countedIntegers(upTo: 10)
        let total = packet.dropFirst().reduce(0, +)
        try tc.assume(total % 13 == 0)
        if total <= 13 { throw Bug.threshold }
    }
    #expect(trip?.blob == "AAEAAAAACgEAAAAA")
}

@Test func totalWithoutShrinking() throws {
    let opts = Options(seed: 275,budget: 1,shrink: false)
    var events = [Event]()
    let trip = try check(opts,observe: { events.append($0) }) { tc in
        let packet = try tc.countedIntegers(upTo: 10)
        if packet.dropFirst().reduce(0, +) >= 13 { throw Bug.threshold }
    }
    #expect(trip?.blob == "AXicY2EAAi5GIMEModhReMwABDgAQQ==")
    #expect(events.map(\.phase) == [.generate,.unreported,.unreported,.unreported,.unreported,.final])
    #expect(try check(opts) { tc in
        let packet = try tc.countedIntegers(upTo: 10, sized: true)
        if packet.dropFirst().reduce(0, +) >= 13 { throw Bug.threshold }
    } == nil)
}

@Test func countedTotalSkipsLengthAndSpareReading() throws {
    let saved = Options(seed: 0,reproduce: "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg==")
    let found = try check(saved) { tc in
        let xs = try tc.countedIntegers(upTo: 8,sized: true)
        let total = xs.dropFirst().reduce(0, +)
        try tc.assume(total % 7 == 0)
        if total == 7 { throw Bug.threshold }
    }
    #expect(found?.blob == "AXicY2YAAi5GIMEEoZghFAsAAkgALg==")
}

@Test func largeCountBoundOnShortRecording() throws {
    let saved = Options(seed: 0,reproduce: "AXicY2YAAi5GIMEEoRgZuJhAFBMAAmYALA==")
    for high in [1026, Int.max] {
        var values = [Int128]()
        _ = try check(saved) { tc in
            values = try tc.countedIntegers(upTo: high,sized: true)
        }
        #expect(values == [2, 1, 513])
    }
    #expect(throws: EngineError.invalidTape) {
        try check(saved) { tc in _ = try tc.countedIntegers(upTo: 1025,sized: true) }
    }
    let short = Options(seed: 0,reproduce: "AAEAAAAACgQAAAD///9/")
    #expect(throws: EngineError.invalidTape) {
        try check(short) { tc in _ = try tc.countedIntegers(upTo: Int.max) }
    }
    #expect(throws: EngineError.invalidSettings) {
        try check(.init(seed: 0)) { tc in _ = try tc.countedIntegers(upTo: 1025) }
    }
}

@Test func dynamicCountedTape() throws {
    let values = [Value.integer(6)] + Array(repeating: Value.integer(0), count: 6)
    let blob = "AXicjcWxCQAADAJB00Rw/4EVXMAv/oiky75gwArCAFs="
    #expect(Tape.encode(values) == blob)
    #expect(try Tape.decode(blob) == values)
    #expect(try Tape.decode("AXicY2cAAi5GIMEGoRiIoAAKwgBb") == values)
    for n in 0...20 {
        let tape = (0..<n).map { Value.integer(Int128($0)) }
        #expect(try Tape.decode(Tape.encode(tape)) == tape)
    }
}

@Test func emptySiblingSpansAndNestedTuple() throws {
    var rows = [[Bool]]()
    _ = try check(.init(seed:635340061526619149,budget:11)) { tc in
        func empty() throws {
            _ = try tc.grouped(.sequence(.boolean)) { try tc.list(0...0) { try tc.boolean() } }
        }
        try tc.grouped(.tuple([.sequence(.boolean),.tuple([.boolean,.boolean]),.sequence(.boolean)])) {
            try empty()
            rows.append(try tc.grouped(.tuple([.boolean,.boolean])) { [try tc.boolean(),try tc.boolean()] })
            try empty()
        }
    }
    #expect(rows.count == 11)
    #expect(rows.last == [false,false])
}

@Test func filterRetryVisibility() throws {
    var trace = [Event]()
    _ = try check(.init(seed:8316709377438139648,budget:64),observe:{ trace.append($0) }) { tc in
        let x = try tc.filtered({ try tc.integer(-5...5) },keeping:{ $0 % 2 != 0 })
        #expect(x % 2 != 0)
    }
    #expect(trace[43].verdict == .interrupted)
    #expect(trace[43].nodes.map(\.value) == [.integer(0),.integer(4),.integer(-4)])
    #expect(trace[44].nodes.map(\.value) == [.integer(3)])
}

@Test func forcedMarkersAndReplayPrefix() throws {
    let tape: [Value] = [.boolean(true),.integer(2),.boolean(false),.integer(0)]
    var result: Event?
    _ = try check(.init(seed:0,reproduce:Tape.encode(tape)),observe:{ result = $0 }) { tc in
        let items = try tc.list(1...2) { try tc.integer(0...3) }
        #expect(items == [2])
    }
    #expect(result?.blob == Tape.encode(Array(tape.prefix(3))))
    #expect(throws:EngineError.self) {
        _ = try check(.init(seed:0,reproduce:Tape.encode(tape))) { tc in
            _ = try tc.list(2...3) { try tc.integer(0...3) }
        }
    }
}

@Test func requiredListPrefixes() throws {
    for threshold: Int128 in [1,2] {
        var events = [Event](), last = [Int128]()
        func property(_ tc: Draws) throws {
            last = try tc.list(3...4) { try tc.integer(0...2) }
            if last.reduce(0,+) >= threshold { throw Bug.threshold }
        }
        let failure = try #require(try check(.init(seed:1451875,budget:1),
            observe:{ events.append($0) },property))
        #expect(last == [0,0,threshold])
        #expect(events.count == (threshold == 1 ? 58 : 63))
        // Distinct cuts exhaust the same prefix and must each be observable.
        for e in events.dropFirst(36).prefix(3) {
            #expect(e.phase == .shrink && e.verdict == .interrupted && !e.accepted)
            #expect(e.nodes.map(\.value) == [.boolean(true),.integer(0),.boolean(true),.integer(2),.boolean(true)])
        }
        let replay = Options(seed:0,reproduce:failure.blob)
        #expect(try check(replay,property)?.blob == failure.blob)
        #expect(try check(replay) { tc in
            let xs = try tc.list(3...4) { try tc.integer(0...2) }
            if xs.reduce(0,+) > threshold { throw Bug.threshold }
        } == nil)
    }
}

@Test func listPassOrderAfterDeletion() throws {
    var events = [Event](), last = [Int128]()
    let failure = try check(.init(seed:1451900,budget:3),observe:{ events.append($0) }) { tc in
        last = try tc.list(3...5) { try tc.integer(0...3) }
        if last.reduce(0,+) >= 9 { throw Bug.threshold }
    }
    #expect(last == [3,3,3])
    #expect(failure?.blob == "AXicY2dgYGBkZOBiBNLMWBgMAAQZADk=")
    try #require(events.count == 198)
    #expect(events[130].accepted)
    func values(_ event: Event) -> [Int128] {
        event.nodes.compactMap { node in
            if case let .integer(n,_) = node { return n }
            return nil
        }
    }
    let probes: [[Int128]] = [[3,0,3], [3,1,3], [3,3,0], [3,3,1], [3,3,2], [1,1,1]]
    #expect(events[131...136].map(values) == probes)
}

@Test func listRedistribution() throws {
    var events = [Event](), last = [Int128]()
    let failure = try check(.init(seed:4347296510,budget:9),observe:{ events.append($0) }) { tc in
        last = try tc.list(5...7) { try tc.integer(0...2) }
        if last.reduce(0,+) >= 4 { throw Bug.threshold }
    }
    #expect(last == [0,0,0,2,2])
    #expect(events.count == 164)
    #expect(events.dropFirst(92).first?.accepted == true)
    #expect(failure?.blob == "AXicfcahAQAABATAe5H99xU17QaJjhd1sAkyAFI=")
}

@Test func sortingDoesNotPromoteFixedPairProbes() throws {
    var events = [Event]()
    _ = try check(.init(seed:8802065995614469676,budget:3),observe:{ events.append($0) }) { tc in
        let xs = try tc.list(2...2) { try tc.integer(0...9) }
        if xs.reduce(0,+) >= 7 { throw Bug.threshold }
    }
    try #require(events.count == 37)
    let attempts: [[Int128]] = events[33...36].map { event in
        event.nodes.compactMap { node in
            if case let .integer(n,_) = node { return n }
            return nil
        }
    }
    #expect(attempts == [[0,1], [7], [7], [0,7]])
}

@Test func selfHostedPairThresholds() throws {
    let outer = try check(.init(seed:15,budget:24)) { source in
        let limit = try source.integer(1...12)
        var last = [Int128]()
        func property(_ tc: Draws) throws {
            last = try tc.list(2...2) { try tc.integer(0...9) }
            if last.reduce(0,+) >= limit { throw Bug.threshold }
        }
        let failure = try #require(try check(.init(seed:1,budget:128),property))
        #expect(last == [max(0,limit-9),min(9,limit)])
        #expect(try check(.init(seed:0,reproduce:failure.blob),property)?.blob == failure.blob)
    }
    #expect(outer == nil)
}

@Test func arbitraryIntegerCodec() throws {
    let one = WideInteger(1)
    for n in [Int128.min, -129, -128, -1, 0, 1, 127, 128, Int128.max] {
        let x = WideInteger(n)
        #expect(x.int128 == n)
        #expect(try Tape.decode(Tape.encode([.wide(x)])) == [.integer(n)])
    }
    for i in [127,128,129,255,256,257,511,512,935,1024] {
        let x = WideInteger.power(i)
        for n in [x-one,x,x+one,-x-one,-x,-x+one] {
            #expect(WideInteger(n.description) == n)
            #expect(WideInteger(signed:n.signed) == n)
            #expect(n + (-n) == WideInteger(0))
            #expect(try Tape.decode(Tape.encode([.exact(n)])) == [.exact(n)])
        }
    }
    #expect(WideInteger.power(127).signed == [UInt8](repeating:0,count:15)+[128,0])
    #expect((-WideInteger.power(127)-one).signed == [UInt8](repeating:255,count:15)+[127,255])
    #expect((WideInteger.power(256)-one).isMultiple(of:UInt64.max))
    #expect(WideInteger("1.0") == nil)
    #expect(WideInteger("-") == nil)
}

@Test func wideThresholds() throws {
    let anchor = WideInteger.power(512)
    let failure = try check(.init(seed:93,budget:16)) { outer in
        let threshold = anchor + WideInteger(try outer.integer(1...12))
        var value = anchor
        func property(_ tc: Draws) throws {
            value = try tc.wideInteger(anchor...(anchor+WideInteger(256)))
            if value >= threshold { throw Bug.threshold }
        }
        let failure = try #require(try check(.init(seed:123),property))
        #expect(value == threshold)
        let replay = Options(seed:0,reproduce:failure.blob)
        #expect(try check(replay,property)?.blob == failure.blob)
        #expect(try check(replay) { tc in
            if try tc.wideInteger(anchor...(anchor+WideInteger(256))) > threshold { throw Bug.threshold }
        } == nil)
        #expect(throws: EngineError.invalidTape) {
            try check(replay) { tc in _ = try tc.wideInteger((-anchor)...WideInteger(0)) }
        }
    }
    #expect(failure == nil)
}

@Test func addressFields() throws {
    var rows = [IPAddress]()
    _ = try check(.init(seed: 6260705749513799524, budget: 11)) { tc in
        rows.append(try tc.ipAddress(.ipv4))
    }
    #expect(rows.count == 11 && rows.last == .ipv4(0x07ec267f))
    let bits = Int128(UInt64.max)
    let blob = Tape.encode([.integer(0), .integer(bits), .integer(bits)])
    var address: IPAddress?
    _ = try check(.init(seed: 0, reproduce: blob)) { tc in
        address = try tc.ipAddress(.ipv6)
    }
    #expect(address == .ipv6(.max))
}

@Test func uuidFields() throws {
    for (fields, expected) in [([Value.boolean(true)], "00000000-0000-0000-0000-000000000000"),
                               ([.boolean(false), .integer(0), .integer(0)], "00000000-0000-0000-0000-000000000001")] {
        var result = ""
        _ = try check(.init(seed: 0, reproduce: Tape.encode(fields))) { tc in
            result = try tc.uuid(allowNil: true).uuidString
        }
        #expect(result == expected)
    }
}

@Test func sizedChoiceLaws() throws {
    var events = [Event]()
    let domain = try ScalarDomain(codec:"utf-8",range:0xd7fe...0xe001,include:"Z",exclude:"\u{e000}")
    let result = try check(.init(seed:1452053,budget:128),observe:{ events.append($0) }) { tc in
        let bytes = try tc.bytes(255...257)
        #expect((255...257).contains(bytes.count))
        let text = try tc.text(3...7,from:domain)
        #expect((3...7).contains(text.unicodeScalars.count))
        #expect(text.unicodeScalars.allSatisfy { [90,0xd7fe,0xd7ff,0xe001].contains($0.value) })
        let empty = try tc.text(0...10,from:ScalarDomain(alphabet:""))
        #expect(empty.isEmpty)
    }
    #expect(result == nil)
    #expect(events.count == 128)
    #expect(events.allSatisfy { $0.nodes.count == 2 })
    #expect(events[0].nodes[0] == .bytes(Array(repeating:0,count:255),255...257))
    #expect(events[0].nodes[1] == .string([90,90,90],3...7,[90...90,0xd7fe...0xd7ff,0xe001...0xe001]))
    #expect(throws: EngineError.invalidSettings) {
        try ScalarDomain(codec:"ascii",range:0...127,include:"🙂")
    }
}

@Test func sizedTapes() throws {
    let xs: [UInt32] = [0x1f642,0x301,0,0x10ffff]
    let data: [UInt8] = [0,0xff,0x80,0]
    let tape = Tape.encode([.bytes(data),.string(xs)])
    let options = Options(seed:0,reproduce:tape)
    let result = try check(options) { tc in
        let bytes = try tc.bytes(4...4)
        let text = try tc.text(4...4)
        #expect(bytes == data)
        #expect(text.unicodeScalars.map(\.value) == xs)
        throw Bug.threshold
    }
    #expect(result?.blob == tape)
    #expect(try check(options) { tc in
        _ = try tc.bytes(0...5)
        _ = try tc.text(0...5)
    } == nil)
    for invalid in [Value.bytes(data),.string([0xd800]),.string([0x110000]),.string([0x41])] {
        #expect(throws: EngineError.invalidTape) {
            try check(.init(seed:0,reproduce:Tape.encode([invalid]))) { tc in
                _ = try tc.text(1...1,from:ScalarDomain(alphabet:"Z"))
            }
        }
    }
    #expect(throws: EngineError.invalidTape) {
        try check(options) { tc in _ = try tc.bytes(0...3) }
    }
}

@Test func unusedTextWords() throws {
    for word: UInt32 in [0xd800,0x110000,.max] {
        let tape = Tape.encode([.integer(0),.string([word])])
        let options = Options(seed:0,reproduce:tape)
        let failure = try check(options) { tc in
            _ = try tc.integer(0...1)
            throw Bug.threshold
        }
        #expect(failure?.blob == Tape.encode([.integer(0)]))
        #expect(throws: EngineError.invalidTape) {
            try check(options) { tc in
                _ = try tc.integer(0...1)
                _ = try tc.text(1...1)
            }
        }
    }
    #expect(throws: EngineError.invalidTape) {
        try Tape.decode("AAIAAAAAAAAEAQAAAP///w==")
    }
}

@Test func floatingTapes() throws {
    let blob = "AAEAAAACNQXqTEdiT84="
    let result = try check(.init(seed:0,reproduce:blob)) { tc in
        let value = try tc.floatingPoint(width:32)
        #expect(value.bitPattern == 0x47ed891d20000000)
        throw Bug.threshold
    }
    #expect(result?.blob == blob)
    let nan: UInt64 = 0xfff0000000000123
    for bits in [nan, (-0.0).bitPattern, Double.leastNonzeroMagnitude.bitPattern] {
        let options = Options(seed:0,reproduce:Tape.encode([.floating(bits)]))
        let replayed = try check(options) { tc in
            let value = try tc.floatingPoint()
            #expect(value.bitPattern == bits)
        }
        #expect(replayed == nil)
        #expect(throws: EngineError.invalidTape) {
            try check(options) { tc in _ = try tc.floatingPoint(width:32,in:0...1) }
        }
    }
    #expect(throws: EngineError.invalidSettings) {
        try check(.init(seed:0)) { tc in _ = try tc.floatingPoint(width:16) }
    }
}

@Test func independentChildOrder() throws {
    let bounds: ClosedRange<Int128> = 0...255
    let tape = Tape.encode([.clone([.integer(4),.clone([.integer(7)])]),.clone([.integer(12)])])
    var events = [Event]()
    let failure = try check(.init(seed: 0,reproduce: tape),observe: { events.append($0) }) { root in
        let left = try root.clone(), right = try root.clone()
        let a = try right.integer(bounds)
        let b = try left.integer(bounds)
        let c = try left.clone().integer(bounds)
        #expect([a,b,c] == [12,4,7])
        throw Bug.threshold
    }
    #expect(failure?.blob == tape)
    #expect(events.count == 1)
    #expect(throws: EngineError.invalidTape) {
        try check(.init(seed: 0,reproduce: tape)) { tc in _ = try tc.clone().boolean() }
    }
    #expect(throws: EngineError.invalidTape) {
        try check(.init(seed: 0,reproduce: tape)) { tc in _ = try tc.integer(bounds) }
    }
}

@Test func clonedPairsStopAtThreshold() throws {
    let thresholds = try check(.init(seed: 1452106,budget: 16)) { outer in
        let target = try outer.integer(1...63)
        func property(_ tc: Draws) throws {
            let stream = try tc.clone().clone()
            let x = try stream.integer(0...127)
            let y = try stream.integer(0...63)
            if x+y >= target { throw Bug.threshold }
        }
        let error = try #require(try check(.init(seed: 52,budget: 64),property))
        #expect(try Tape.decode(error.blob) == [.clone([.clone([.integer(0),.integer(target)])])])
        let replay = Options(seed: 0,reproduce: error.blob)
        #expect(try check(replay,property)?.blob == error.blob)
        let fixed = try check(replay) { tc in
            let stream = try tc.clone().clone()
            if try stream.integer(0...127) + stream.integer(0...63) > target { throw Bug.threshold }
        }
        #expect(fixed == nil)
    }
    #expect(thresholds == nil)
}

// Pinned 300-byte V1 body. The 258-byte match takes no extra length bits.
@Test func fullShortBlock() throws {
    let blob = "AXic7cABEQAAAMHAOVH07yiCAl6AI24rL0sAKQ=="
    let tape: [Value] = [.bytes(Array(repeating:0,count:291))]
    #expect(Tape.encode(tape) == blob)
    #expect(try Tape.decode(blob) == tape)
}

// F258. The reduced list forces eight-bit codes in a seven-bit header.
@Test func limitedHeaderWidths() throws {
    let values: [Int128] = [
        -63, -1811, 6103, 428, 28664, -128, -2603, -2218,
        32766, 417, -6769, 2983, -8, 12456, 27038, -2876,
        -371, 6469, 2019, -407, -29, -20379, -24741, 335,
        -981, -32768, 20419, -571, 17403, 8989, -3263
    ]
    let tape = values.map(Value.integer)
    let saved = "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="
    #expect(Tape.encode(tape) == saved)
    #expect(try Tape.decode(saved) == tape)
}

@Test func distantIntegerCopies() throws {
    func verify(_ prefix: [UInt8], distance: Int, count: Int, saved: String) throws {
        var bytes = [UInt8](repeating: 0, count: count)
        for i in prefix.indices {
            bytes[i] = prefix[i]
            bytes[distance + i] = prefix[i]
        }
        bytes[count - 1] = 1
        let tape = [Value.wide(WideInteger(signed: bytes))]
        #expect(Tape.encode(tape) == saved)
        #expect(try Tape.decode(saved) == tape)
    }
    try verify([0,1,0,1,0,1,0,1,0,1], distance: 1004, count: 1015,
               saved: "AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER")
    try verify(Array("ABCDEFGHIJK".utf8), distance: 4050, count: 4086,
               saved: "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW")
}

@Test func distantCountedCopies() throws {
    // The repeated 65,600 uses distances 5,579 and 8,171 (slots 24 and 25).
    for (count, saved) in [
        (700, "AXic7dihFcAgFAPAQN2fqqN1sHa3wnssgMCdycXF5+tJasbbU9fwTku1Uc4yJ5+QJEmSJEmSJHddV+4PBiB47Q=="),
        (1024, "AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4"),
    ] {
        var readings = [Value.integer(Int128(count)), .integer(65600)]
        readings += Array(repeating: .integer(1), count: 14)
        readings += Array(repeating: .integer(128), count: count - 16)
        readings.append(.integer(65600))
        #expect(try Tape.decode(saved) == readings)
        #expect(Tape.encode(readings) == saved)
    }
}
