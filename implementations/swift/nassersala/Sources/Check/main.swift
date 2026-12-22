import Hegel
import Conformance

try Harness(bounds: Int128(Int64.min)...Int128(Int64.max),integer: { source,range in
    let g = Gen<Int64>.int(in: Int64(range.lowerBound)...Int64(range.upperBound))
    return Int128(try TestCase(source).draw(g))
},boolean: { source,p in
    try TestCase(source).draw(.bool(probability:p))
}).main()
