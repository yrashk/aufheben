import Foundation
import Hegel
import Conformance

try Harness(clone: { try TestCase($0).clone().source }, floating: { source,width,bounds in
    try TestCase(source).draw(Gen<Double>.floatingPoint(width:width,in:bounds))
},bytes: { source,size in
    try TestCase(source).draw(Gen<[UInt8]>.bytes(in:size))
},text: { source,size,domain in
    try TestCase(source).draw(Gen<String>.text(in:size,from:domain))
},address: { source,range in
    try TestCase(source).draw(Gen<IPAddress>.ipAddress(range))
},uuid: { source,version,allowNil in
    try TestCase(source).draw(Gen<UUID>.uuid(version: version, allowNil: allowNil))
},integer: { source,range in
    try TestCase(source).draw(.integers(in:range))
},wide: { source,range in
    try TestCase(source).draw(Gen<WideInteger>.wideInteger(in:range))
},boolean: { source,p in
    try TestCase(source).draw(.booleans(probability:p))
},tree: { source,depth,leaves,range in
    let leaf = Gen<IntegerTree> { tc in .leaf(try tc.draw(.integers(in:range))) }
    return try TestCase(source).draw(.binaryTree(depth:depth,leaves:leaves,leaf:leaf,branch:IntegerTree.pair))
}).main()
