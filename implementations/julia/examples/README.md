# More examples

## Which prices belong to the receipt?

<!-- example:receipt-prefix:2 -->

### Motivation

A scanner writes the item count before the prices. A recording can hold more prices than the scanner consumes. Could a leftover price change the bill?

### The property

For a count of two, only the next two prices contribute to the bill. Test the claim that the total stays below seven on a recording that also contains an eight.

### Implementation

Open [examples/receipt.jl](receipt.jl) after completing setup in the manual.

```julia
using Aufheben

tape = Aufheben.blob([2, 3, 4, 8])
rule = Dict("kind"=>"counted-sum", "lo"=>0, "hi"=>8, "sized"=>true, "fail_at"=>7)
# Replay consumes the count and two prices, leaving the spare eight unread.
event = Aufheben.replay(rule, tape)
println(event["draws"], " ", event["verdict"])
```

### Run it

```sh
julia --project examples/receipt.jl
```

Expect `Any[2, 3, 4] fail`. The count appears alongside the prices.

### Break it

Change `"fail_at"=>7` to `"fail_at"=>8` and rerun. Expect `Any[2, 3, 4] pass`. Restore seven.

### Understand the result

Three plus four reaches seven exactly. If the scanner had included the leftover eight, raising the threshold by one would still have failed.

### Explore further

Replace the final eight with zero. Why do both thresholds give the same respective answers as before?

## Can a packet lose two readings?

<!-- example:shorter-packet:2 -->

### Motivation

An offline sensor should send empty packets. A report full of readings can obscure the simplest way the sensor violated that rule.

### The property

For every packet with zero to ten readings, require an empty tuple. This deliberately fails as soon as the generator sends any data.

### Implementation

Open [examples/packet.jl](packet.jl) after completing setup in the manual.

```julia
using Aufheben

# A packet starts with the number of readings that follow.
packet = chain(integers(0, 10)) do n
    tuples(ntuple(_ -> integers(0, 10), n)...)
end

for shrink in (false, true)
    try
        # Keep the seed fixed so both searches start with the same packet.
        check(isempty, packet; seed=275, cases=1, shrink)
        error("expected a nonempty packet")
    catch failure
        failure isa PropertyFailure || rethrow()
        println(failure.value, "  ", failure.blob)
    end
end
```

### Run it

```sh
julia --project examples/packet.jl
```

The first line starts with `(7, 3, 3)`. With shrinking enabled the second starts with `(0,)`. Each line ends with a replay recording.

### Break it

Replace `isempty` with `xs -> length(xs) < 2` and rerun. The reduced packet is now `(0, 0)`. Restore `isempty`.

### Understand the result

The first draw decides how many readings to generate. A count of zero passes both rules. One reading still violates the original rule, even if that reading is zero. The changed rule requires two readings to fail.

### Explore further

Require fewer than three readings. Which parts of the original packet can still shrink?

## Why replace a reading when shrinking a packet?

<!-- example:fresh-suffix:2 -->

### Motivation

A quiet sensor may send any number of zero readings. Trimming a noisy packet can accidentally remove its only sign of activity.

### The property

Generate up to two readings between zero and two. Test the conjecture that every reading is zero. An empty packet satisfies this rule.

### Implementation

Open [examples/quiet.jl](quiet.jl) after completing setup in the manual.

```julia
using Aufheben

packet = chain(integers(0, 2)) do n
    # When the reducer changes n, build exactly that many new draws.
    tuples(ntuple(_ -> integers(0, 2), n)...)
end
quiet(xs) = all(iszero, xs)

function diagnose()
    try
        check(quiet, packet; seed=7, cases=1, shrink=true)
    catch failure
        failure isa PropertyFailure || rethrow()
        println("Smallest found ", failure.value)
        return
    end
    println("Passed")
end

println("First packet ", sample(packet; seed=7))
diagnose()
```

### Run it

```sh
julia --project examples/quiet.jl
```

Expect `First packet (0, 1)` and then `Smallest found (1,)`.

### Break it

Replace `all(iszero, xs)` with `all(x -> x <= 1, xs)` and rerun. The program prints `Passed` for this one packet. Restore the original rule.

### Understand the result

Keeping only the first reading gives `(0,)`, which passes. The reducer tries fresh readings for the shorter packet. A single one still violates the rule. The search has a limited number of retries, so it can miss a smaller failure.

### Explore further

Disable shrinking. Does the first failure change? Now increase the number of cases with the relaxed rule. A reading of two can still refute it.
