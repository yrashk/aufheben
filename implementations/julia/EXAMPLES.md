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
