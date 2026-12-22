import Hegel
import Conformance
import Aufheben

try Harness(bounds: Int128(Int64.min)...Int128(Int64.max),integer: { source,range in
    let g = Gen<Int64>.int(in: Int64(range.lowerBound)...Int64(range.upperBound))
    do { return Int128(try TestCase(source).draw(g)) }
    catch HegelError.stopTest { throw EngineError.invalidTape }
},boolean: { source,p in
    do { return try TestCase(source).draw(.bool(probability:p)) }
    catch HegelError.stopTest { throw EngineError.invalidTape }
}).main()
