# Julia

<!-- manual:2 -->

Squaring a signed integer should give a nonnegative result. Choose a range small
enough to avoid overflow.

## Set up

Use 64-bit Julia 1.11 and install the project dependencies once. Start at the
repository root.

```sh
cd implementations/julia
julia --project -e 'using Pkg; Pkg.instantiate()'
```

## Write a property

Create `square.jl`.

```julia
using Aufheben

# The do block returns the verdict for one generated integer.
check(integers(-100,100),seed=123) do x
    x*x >= 0
end
```

Julia passes the do block as the property. Each draw becomes `x`. A false return
stops the run.

## Run it

```sh
julia --project square.jl
```

A successful run exits quietly.

## See it fail

Change `>=` to `>` and run again. The first input, zero, raises a `PropertyFailure`
because its square is also zero. Restore `>=`.

## Try it yourself

Try a range starting at one. Why does the strict comparison now pass?

## Test a function

Save this as `distance.jl`. The distance to zero should be the same on either side.

```julia
using Aufheben

distance(x) = abs(x)
symmetric(x) = distance(x) == distance(-x)
# Shrinking reruns symmetric, so keep it independent of earlier calls.
check(symmetric, integers(-100, 100); seed=123, cases=100, shrink=true)
```

```sh
julia --project distance.jl
```

The script exits quietly. Return `x` instead of `abs(x)` and any nonzero input breaks
symmetry.

## What could still pass?

A constant zero is symmetric too. Require the distance of every nonnegative input to equal that input. Together with symmetry, this determines the answer on both sides of zero.

## Repeat a failure

With the broken distance function, seed 123 and 100 cases, the first
nonzero input is −2. With `shrink=true` the runner reduces it to 1.
Use `shrink=false` to inspect the first failure instead.

Catch the `PropertyFailure` as `err` and save `err.blob`. Run
`check(symmetric, integers(-100, 100); reproduce=err.blob)` to test
the reduced input alone. Restore `abs(x)` and replay again. Julia now
reports that the failure did not reproduce. Remove the replay argument
to resume generation.

To try a changing number of inputs, run [examples/packet.jl](examples/packet.jl) with
`julia --project examples/packet.jl`. The `chain` combinator lets the first draw
set the length of the tuple. The count falls from three to one before
the surviving reading falls to zero. This reducer works with integer
and Boolean choices. A dependent branch that needs more draws than
the recorded input supplies cannot be reduced this way.
