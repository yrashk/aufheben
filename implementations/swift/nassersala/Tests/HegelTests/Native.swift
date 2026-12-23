import Foundation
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

@Test func wideDependentInterval() throws {
    let base = try #require(WideInteger("1361129467683753853853498429727072845824")) // 2^130
    let top = try #require(WideInteger("1361129467683753853853498429727072845951"))
    let endpoints = Gen<WideInteger>.wideInteger(in: base...top)
    var rows = [[WideInteger]]()
    let triple = Gen<[WideInteger]> { tc in
        let a = try tc.draw(endpoints)
        let b = try tc.draw(endpoints)
        let c = try tc.draw(Gen<WideInteger>.wideInteger(in: min(a,b)...max(a,b)))
        return [a,b,c]
    }
    try forAll(triple,testCases:12,seed:0) { row in
        rows.append(row)
    }
    let a = try #require(WideInteger("1361129467683753853853498429727072845890")) // +66
    let b = try #require(WideInteger("1361129467683753853853498429727072845838")) // +14
    let c = try #require(WideInteger("1361129467683753853853498429727072845876")) // +52
    #expect(Array(rows.suffix(3)) == [[a,b,c],[b,b,b],[a,a,a]])
}

@Test func dependentInterval() throws {
    let triple = Gen<[Int64]> { tc in
        let bit = Gen<Int64>.int(in: 0...1)
        let a = try tc.draw(bit)
        let b = try tc.draw(bit)
        let c = try tc.draw(.int(in: min(a,b)...max(a,b)))
        return [a,b,c]
    }
    var rows = [[Int64]]()
    try forAll(triple,testCases: 11,seed: 15_755_400_384_264_957_320) { row in
        rows.append(row)
        #expect((min(row[0],row[1])...max(row[0],row[1])).contains(row[2]))
    }
    #expect(Array(rows.suffix(2)) == [[1,0,0],[1,1,1]])
    // The tapes are [0,0,0] and [0,0,1]. Only the former can replay.
    #expect(try replay(triple,blob:"AAMAAAAACgEAAAAAAAoBAAAAAAAKAQAAAAA=") == [0,0,0])
    #expect(throws: HegelError.self) {
        try replay(triple,blob:"AAMAAAAACgEAAAAAAAoBAAAAAAAKAQAAAAE=")
    }
}

@Test func unsignedSeam() throws {
    let pivot = Int128(1) << 63
    let range = (pivot - 2)...(pivot + 2)
    var values = Set<Int128>()
    try forAll(Gen<Int128>.wideInteger(in:range),testCases: 32,seed: 8) { n in
        #expect(range.contains(n))
        values.insert(n)
    }
    #expect(values.contains(range.lowerBound))
    #expect(values.contains(range.upperBound))
}

@Test func generatedArraysAndReplay() throws {
    let item = oneOf([element(of:[0,1]),element(of:[2,3])])
    let recipe = array(of:item,count:2...5)
    var examples = [[Int]]()
    try forAll(recipe,testCases:64,seed:123) { xs in
        #expect((2...5).contains(xs.count))
        #expect(xs.allSatisfy { (0...3).contains($0) })
        examples.append(xs)
    }
    #expect(examples.first == [0,0])
    #expect(Set(examples.map(\.count)).count > 1)
    do {
        try forAll(recipe,seed:123) { _ in throw Witness.threshold }
        Issue.record("Missing failure")
    } catch let failure as PropertyFailure {
        let blob = try #require(failure.failures.first?.reproduceBlob)
        #expect(try replay(recipe,blob:blob) == [0,0])
        #expect(throws: (any Error).self) { try replay(array(of:item,count:4...5),blob:blob) }
    }
}

@Test func shrinkArrayAndReplay() throws {
    let recipe = array(of:Gen<Int>.int(in:0...2),count:3...4)
    do {
        try forAll(recipe,testCases:1,seed:1451875) { xs in
            if xs.reduce(0,+) >= 2 { throw Witness.threshold }
        }
        Issue.record("Missing array failure")
    } catch let failure as PropertyFailure {
        let blob = try #require(failure.failures.first?.reproduceBlob)
        #expect(try replay(recipe,blob:blob) == [0,0,2])
    }
}

@Test func treeRetry() throws {
    let tree = binaryTree(depth:2,leaves:11,leaf:Gen<Int>.int(in: -3...3),branch:{ $0+$1 })
    let tape = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
    #expect(try replay(tree,blob:tape) == 3)
    try forAll(binaryTree(depth:5,leaves:7,leaf:Gen<Int>.int(in:1...1),branch:{ $0+$1 }),
               testCases:100,seed:1451970) { count in
        #expect((1...7).contains(count))
    }
}

@Test func wideIntegerReplay() throws {
    let edge = try #require(WideInteger("170141183460469231731687303715884105728"))
    let lo = try #require(WideInteger("170141183460469231731687303715884105726"))
    let hi = try #require(WideInteger("170141183460469231731687303715884105984"))
    let gen = Gen<WideInteger>.wideInteger(in:lo...hi)
    do {
        try forAll(gen,seed:6) { n in
            if n >= edge { throw Witness.threshold }
        }
        Issue.record("Missing wide failure")
    } catch let failure as PropertyFailure {
        let blob = try #require(failure.failures.first?.reproduceBlob)
        #expect(try replay(gen,blob:blob) == edge)
    }
}

@Test func addressAndUUIDReplay() throws {
    let recipe = zip(Gen<IPAddress>.ipAddress(.subnet(base: 0xc0000200, prefix: 24)),
                     Gen<UUID>.uuid(version: 4))
    var last: (IPAddress, UUID)?
    do {
        try forAll(recipe, testCases: 1, seed: 1452046) { value in
            last = value
            throw Witness.threshold
        }
        Issue.record("Missing address failure")
    } catch let failure as PropertyFailure {
        let blob = try #require(failure.failures.first?.reproduceBlob)
        let value = try replay(recipe, blob: blob)
        let expected = try #require(last)
        #expect(value.0 == expected.0 && value.1 == expected.1)
        #expect(value.1.uuid.6 >> 4 == 4 && value.1.uuid.8 >> 6 == 2)
        #expect(throws: (any Error).self) {
            try replay(Gen<IPAddress>.ipAddress(.subnet(base: 0, prefix: 32)), blob: blob)
        }
    }
}

@Test func sizedValues() throws {
    let text = Gen<String>.text(in:3...5,from:ScalarDomain(alphabet:"\u{301}"))
    try forAll(zip(text,Gen<[UInt8]>.bytes(in:0...10)),testCases:64,seed:1452053) { pair in
        #expect((3...5).contains(pair.0.unicodeScalars.count))
        #expect(pair.0.count == 1)
        #expect(pair.1.count <= 10)
    }
}

@Test func sizedReplay() throws {
    let recipe = zip(Gen<[UInt8]>.bytes(in: 1...5),
                     Gen<String>.text(in: 3...4, from: ScalarDomain(alphabet: "🙂\u{301}")))
    var last: ([UInt8], String)?
    do {
        try forAll(recipe, testCases: 1, seed: 1452053) { value in
            last = value
            throw Witness.threshold
        }
        Issue.record("Missing bytes and text failure")
    } catch let failure as PropertyFailure {
        let blob = try #require(failure.failures.first?.reproduceBlob)
        let value = try replay(recipe, blob: blob)
        let expected = try #require(last)
        #expect(value.0 == expected.0 && value.1.utf8.elementsEqual(expected.1.utf8))
        #expect(throws: (any Error).self) {
            try replay(Gen<[UInt8]>.bytes(in: 0...0), blob: blob)
        }
    }
}

@Test func floatingReplay() throws {
    let recipe = Gen<Double>.floatingPoint(width:32)
    var last: UInt64?
    do {
        try forAll(recipe, testCases: 1, seed: 9) { value in
            last = value.bitPattern
            throw Witness.threshold
        }
        Issue.record("Missing floating-point failure")
    } catch let failure as PropertyFailure {
        let blob = try #require(failure.failures.first?.reproduceBlob)
        #expect(try replay(recipe, blob: blob).bitPattern == last)
        #expect(throws: (any Error).self) {
            try replay(Gen<Double>.floatingPoint(in: 1...1), blob: blob)
        }
    }
}

@Test func clonedIntegerThreshold() throws {
    let gen = Gen<Int64> { tc in
        let child = try tc.clone()
        return try child.draw(.int(in: 0...127))
    }
    do {
        try forAll(gen, testCases: 64, seed: 52) { x in
            if x >= 13 { throw Witness.threshold }
        }
        Issue.record("No cloned counterexample")
    } catch let failure as PropertyFailure {
        let blob = try #require(failure.failures.first?.reproduceBlob)
        #expect(try replay(gen,blob:blob) == 13)
        #expect(throws: HegelError.self) { try replay(Gen<Int64>.int(in: 0...127),blob:blob) }
    }
}
