# More examples

## Which prices belong to the receipt?

A scanner records how many prices to read before writing the prices.
Can a leftover value change the bill? Run `julia --project=.` here.

```julia
using Aufheben
tape = Aufheben.blob([2, 3, 4, 8])
rule = Dict("kind"=>"counted-sum", "lo"=>0, "hi"=>8, "sized"=>true, "fail_at"=>7)
event = Aufheben.replay(rule, tape)
event["draws"]      # [2, 3, 4]
event["verdict"]    # "fail"
```

The leading 2 selects the next two prices. They total seven. Change
`rule["fail_at"]` to 8 and replay the same tape. The check passes.

## Can a packet lose two readings?

Suppose a sensor is offline and should send only empty packets.
Build the readings from the count, then deliberately let the generator
send a nonempty packet. Open [packet.jl](packet.jl).

```julia
using Aufheben

# A packet starts with the number of readings that follow.
packet = chain(integers(0, 10)) do n
    tuples(ntuple(_ -> integers(0, 10), n)...)
end

for shrink in (false, true)
    try
        check(isempty, packet; seed=275, cases=1, shrink)
        error("expected a nonempty packet")
    catch failure
        failure isa PropertyFailure || rethrow()
        println(failure.value, "  ", failure.blob)
    end
end
```

```sh
julia --project packet.jl
```

The first run reports `(7, 3, 3)`. Shrinking the count to zero would
make the property pass. A count of one still fails. The second run
reports `(0,)`, a tuple with one reading. The recording now contains
only the count and that reading. Change `isempty` to `xs -> length(xs) < 2`
to see why two readings must survive.
