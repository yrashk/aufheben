# Julia

<!-- manual:1 -->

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
check(symmetric, integers(-100, 100); seed=123, cases=100)
```

```sh
julia --project distance.jl
```

The script exits quietly. Return `x` instead of `abs(x)` and any nonzero input breaks
symmetry.

## What could still pass?

A constant zero is symmetric too. Require the distance of every nonnegative input to equal that input. Together with symmetry, this determines the answer on both sides of zero.

## Repeat a failure

Run the same script with seed 123 and 100 cases. To replay only the first failure,
catch the exception as `err` and use `check(symmetric, integers(-100, 100);
reproduce=err.blob)`. Restore `abs(x)` to fix the function.

**API gap** The callback API stops at the first failure without shrinking it.
