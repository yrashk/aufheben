# Aufheben for Julia

Native Julia 1.11 package. The worker and tests use JSON.jl for the portable protocol. The runtime has no Rust library, subprocess or fixture dependency.

```julia
using Aufheben

check(integers(-100,100),seed=123) do x
    x*x >= 0
end
```

Run from this directory on 64-bit Julia.

```sh
julia --project -e 'using Pkg; Pkg.instantiate()'
julia --project test/runtests.jl
julia --project worker.jl
```

The [worker](../../properties/README.md) reads one request per line. Integer generation includes 64-bit boundaries, narrow CDF windows and the two-word range sampler. The portable interpreter shrinks scalar and affine thresholds and nonnegative list sums. The public API offers integer and boolean generators, mapping, sampling and first-failure checks. Arbitrary callbacks still need shrinking, rejection and replay support. See [open coverage](../../CONFORMANCE.md).

Distribution algorithms follow Hegel and the other Aufheben ports. See [Hegel's license](LICENSE.hegel), [the SunPro notice for the inverse-CDF tail](LICENSE.expm1) and [source inventory](../PORTS.md).

Tested on Julia 1.11.9 with JSON.jl 1.14.0. The initial gate matched 626 runs, 21,875 calls and 196 raw failure replays. The verifier skips 66 runs involving text, bytes, floats or recursive trees.
