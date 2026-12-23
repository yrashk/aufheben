import Hegel
import Conformance

try Harness(integer: { source,range in
    try TestCase(source).draw(.integers(in:range))
},wide: { source,range in
    try TestCase(source).draw(Gen<WideInteger>.wideInteger(in:range))
},boolean: { source,p in
    try TestCase(source).draw(.booleans(probability:p))
},tree: { source,depth,leaves,range in
    let leaf = Gen<IntegerTree> { tc in .leaf(try tc.draw(.integers(in:range))) }
    return try TestCase(source).draw(.binaryTree(depth:depth,leaves:leaves,leaf:leaf,branch:IntegerTree.pair))
}).main()
