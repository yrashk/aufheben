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
