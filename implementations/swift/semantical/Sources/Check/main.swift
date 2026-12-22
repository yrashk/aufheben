import Hegel
import Conformance

try Harness(integer: { source,range in
    try TestCase(source).draw(.integers(in:range))
},boolean: { source,p in
    try TestCase(source).draw(.booleans(probability:p))
}).main()
