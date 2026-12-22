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
},boolean: { source,p in
    do { return try TestCase(source).draw(.bool(probability:p)) }
    catch HegelError.stopTest { throw EngineError.invalidTape }
}).main()
