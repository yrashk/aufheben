import Hegel
import Conformance
import Aufheben

try Harness(integer: { source,range in
    do {
        let tc = TestCase(source)
        if let lo = Int64(exactly: range.lowerBound), let hi = Int64(exactly: range.upperBound) {
            return Int128(try tc.draw(Gen<Int64>.int(in: lo...hi)))
        }
        return try tc.draw(.wideInteger(in: range))
    }
    catch HegelError.stopTest { throw EngineError.invalidTape }
},wide: { source,range in
    try TestCase(source).draw(Gen<WideInteger>.wideInteger(in:range))
},boolean: { source,p in
    do { return try TestCase(source).draw(.bool(probability:p)) }
    catch HegelError.stopTest { throw EngineError.invalidTape }
},tree: { source,depth,leaves,range in
    let leaf = Gen<Int128>.wideInteger(in:range).map { IntegerTree.leaf($0) }
    let gen = binaryTree(depth:depth,leaves:leaves,leaf:leaf,branch:{ .pair($0,$1) })
    do { return try TestCase(source).draw(gen) }
    catch HegelError.stopTest { throw EngineError.invalidTape }
}).main()
