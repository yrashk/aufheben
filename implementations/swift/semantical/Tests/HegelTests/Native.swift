import Foundation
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

@Test func wideDependentInterval() throws {
    let base = try #require(WideInteger("1361129467683753853853498429727072845824")) // 2^130
    let top = try #require(WideInteger("1361129467683753853853498429727072845951"))
    let endpoints = Gen<WideInteger>.wideInteger(in: base...top)
    var rows = [[WideInteger]]()
    try property(settings:Settings(testCases:12,seed:.fixed(0))) { tc in
        let a = try tc.draw(endpoints)
        let b = try tc.draw(endpoints)
        let c = try tc.draw(Gen<WideInteger>.wideInteger(in: min(a,b)...max(a,b)))
        rows.append([a,b,c])
    }
    let a = try #require(WideInteger("1361129467683753853853498429727072845890")) // +66
    let b = try #require(WideInteger("1361129467683753853853498429727072845838")) // +14
    let c = try #require(WideInteger("1361129467683753853853498429727072845876")) // +52
    #expect(Array(rows.suffix(3)) == [[a,b,c],[b,b,b],[a,a,a]])
}

@Test func dependentInterval() throws {
    let settings = Settings(testCases: 11,seed: .fixed(15_755_400_384_264_957_320))
    var rows = [[Int]]()
    func triple(_ tc: borrowing TestCase) throws {
        let a = try tc.draw(.integers(in: 0...1))
        let b = try tc.draw(.integers(in: 0...1))
        let range = min(a,b)...max(a,b)
        let c = try tc.draw(.integers(in: range))
        #expect(range.contains(c))
        rows.append([a,b,c])
    }
    try property(settings:settings,triple)
    #expect(Array(rows.suffix(2)) == [[1,0,0],[1,1,1]])
    rows.removeAll()
    // The tapes are [0,0,0] and [0,0,1]. Only the former can replay.
    try property(settings:settings,reproducing:["AAMAAAAACgEAAAAAAAoBAAAAAAAKAQAAAAA="],triple)
    #expect(rows == [[0,0,0]])
    #expect(throws: RunError.self) {
        try property(settings:settings,reproducing:["AAMAAAAACgEAAAAAAAoBAAAAAAAKAQAAAAE="],triple)
    }
    #expect(rows.count == 1)
}

@Test func arrayBoundsUniquenessAndPermutations() throws {
    try property(settings:Settings(testCases:64,seed:.fixed(123))) { tc in
        let values = try tc.draw(.arrays(of:.integers(in:0...8),size:2..<5).uniqued())
        #expect((2..<5).contains(values.count))
        #expect(Set(values).count == values.count)
        let keys = try tc.draw(.sets(of:.integers(in:0...10),size:1...3))
        #expect((1...3).contains(keys.count))
        let order = try tc.draw(.permutations(of:[1,1,2,3]))
        #expect(order.sorted() == [1,1,2,3])
    }
}

@Test func shrinkArrayAndReplay() throws {
    let settings = Settings(testCases:1,seed:.fixed(1451875))
    var last = [Int]()
    func test(_ tc: borrowing TestCase) throws {
        last = try tc.draw(.arrays(of:.integers(in:0...2),size:3...4))
        if last.reduce(0,+) >= 2 { throw Witness.threshold }
    }
    do {
        try property(settings:settings,test)
        Issue.record("Missing array failure")
    } catch let failure as PropertyFailure {
        #expect(last == [0,0,2])
        last = []
        #expect(throws: PropertyFailure.self) {
            try property(settings:settings,reproducing:[failure.blob],test)
        }
        #expect(last == [0,0,2])
    }
}

@Test func treeRetry() throws {
    let tape = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
    let settings = Settings(testCases:12,seed:.fixed(3812040369152456223))
    var rows = [Int]()
    try property(settings:settings,reproducing:[tape]) { tc in
        rows.append(try tc.draw(.binaryTree(depth:2,leaves:11,leaf:.integers(in: -3...3),branch:+)))
    }
    #expect(rows == [3])
    rows.removeAll()
    try property(settings:settings) { tc in
        rows.append(try tc.draw(.binaryTree(depth:1,leaves:127,leaf:.integers(in:1...1),branch:+)))
    }
    #expect(rows.count == 12 && rows.last == 1)
}

@Test func wideIntegerReplay() throws {
    let edge = try #require(WideInteger("-170141183460469231731687303715884105729"))
    let lo = try #require(WideInteger("-170141183460469231731687303715884105985"))
    let hi = try #require(WideInteger("-170141183460469231731687303715884105727"))
    let gen = Gen<WideInteger>.wideInteger(in:lo...hi)
    let settings = Settings(testCases:100,seed:.fixed(6))
    var values = [WideInteger]()
    func test(_ tc: borrowing TestCase) throws {
        let n = try tc.draw(gen)
        values.append(n)
        if n <= edge { throw Witness.threshold }
    }
    do {
        try property(settings:settings,test)
        Issue.record("Missing wide failure")
    } catch let failure as PropertyFailure {
        #expect(values.last == edge)
        values.removeAll()
        #expect(throws: PropertyFailure.self) {
            try property(settings:settings,reproducing:[failure.blob],test)
        }
        #expect(values == [edge])
    }
}

@Test func addressAndUUIDReplay() throws {
    let settings = Settings(testCases: 1, seed: .fixed(1452047))
    var values: [(IPAddress, UUID)] = []
    func test(_ tc: borrowing TestCase) throws {
        let address = try tc.draw(Gen<IPAddress>.ipAddress(.ipv6))
        let id = try tc.draw(Gen<UUID>.uuid(version: 5))
        values.append((address, id))
        throw Witness.threshold
    }
    do {
        try property(settings: settings, test)
        Issue.record("Missing address failure")
    } catch let failure as PropertyFailure {
        let expected = try #require(values.last)
        values.removeAll()
        try property(settings: settings, reproducing: [failure.blob]) { tc in
            let address = try tc.draw(Gen<IPAddress>.ipAddress(.ipv6))
            let id = try tc.draw(Gen<UUID>.uuid(version: 5))
            values.append((address, id))
        }
        #expect(values.count == 1)
        let (address, id) = try #require(values.last)
        #expect(address == expected.0 && id == expected.1)
        #expect(id.uuid.6 >> 4 == 5 && id.uuid.8 >> 6 == 2)
    }
}

@Test(.hegel.seed(1452053).testCases(64).phases([.generate]))
func sizedValues() throws {
    try property { tc in
        let value = try tc.draw(Gen<String>.text(in:3...5,from:ScalarDomain(alphabet:"\u{301}")))
        let bytes = try tc.draw(Gen<[UInt8]>.bytes(in:0...10))
        #expect((3...5).contains(value.unicodeScalars.count))
        #expect(value.count == 1)
        #expect(bytes.count <= 10)
    }
}

@Test func sizedReplay() throws {
    let settings = Settings(testCases: 1, seed: .fixed(1452053))
    var values: [([UInt8], String)] = []
    func draw(_ tc: borrowing TestCase) throws {
        let bytes = try tc.draw(Gen<[UInt8]>.bytes(in: 1...5))
        let text = try tc.draw(Gen<String>.text(in: 3...4, from: ScalarDomain(alphabet: "🙂\u{301}")))
        values.append((bytes, text))
    }
    do {
        try property(settings: settings) { tc in
            try draw(tc)
            throw Witness.threshold
        }
        Issue.record("Missing bytes and text failure")
    } catch let failure as PropertyFailure {
        let expected = try #require(values.last)
        values.removeAll()
        try property(settings: settings, reproducing: [failure.blob], draw)
        #expect(values.count == 1)
        let value = try #require(values.last)
        #expect(value.0 == expected.0 && value.1.utf8.elementsEqual(expected.1.utf8))
    }
}

@Test func floatingReplay() throws {
    let settings = Settings(testCases: 1, seed: .fixed(9))
    var values: [UInt64] = []
    func draw(_ tc: borrowing TestCase) throws {
        values.append(try tc.draw(Gen<Double>.floatingPoint(width:32)).bitPattern)
    }
    do {
        try property(settings: settings) { tc in
            try draw(tc)
            throw Witness.threshold
        }
        Issue.record("Missing floating-point failure")
    } catch let failure as PropertyFailure {
        let expected = try #require(values.last)
        values.removeAll()
        try property(settings: settings, reproducing: [failure.blob], draw)
        #expect(values == [expected])
    }
}

@Test func clonedIntegerThreshold() throws {
    let settings = Settings(testCases: 64,seed: .fixed(52))
    var values = [Int]()
    func check(_ tc: borrowing TestCase) throws {
        let child = try tc.clone()
        let x = try child.draw(.integers(in: 0...127))
        values.append(x)
        if x >= 13 { throw Witness.threshold }
    }
    do {
        try property(settings:settings,check)
        Issue.record("No cloned counterexample")
    } catch let failure as PropertyFailure {
        #expect(values.last == 13)
        values.removeAll()
        #expect(throws: PropertyFailure.self) {
            try property(settings:settings,reproducing:[failure.blob],check)
        }
        #expect(values == [13])
    }
}
