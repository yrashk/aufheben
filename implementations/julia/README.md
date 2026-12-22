# Aufheben for Julia

Native Julia 1.11 package. The worker and tests use JSON.jl for the portable protocol. Replay uses libz shipped with Julia on Linux. The runtime has no Rust library, subprocess or fixture dependency.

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

The [worker](../../properties/README.md) reads one request per line. Integer generation includes 64-bit boundaries, narrow CDF windows and the two-word range sampler. The portable interpreter shrinks scalar and affine thresholds and nonnegative list sums. The public API offers integer, boolean, float, text and byte generators, mapping, sampling and first-failure checks. Arbitrary callbacks still need shrinking, rejection and replay support. See [open coverage](../../CONFORMANCE.md).

Distribution algorithms follow Hegel and the other Aufheben ports. See [Hegel's license](LICENSE.hegel), [the SunPro notice for the inverse-CDF tail](LICENSE.expm1) and [source inventory](../PORTS.md).

Tested on Julia 1.11.9 with JSON.jl 1.14.0. The native verifier matched all 701 runs, 24,005 calls and 196 failure replays. The worker also passed the [historical audit](../../properties/reports/julia-audit.json) of 3,224 inputs and 12 reduced witnesses, [250 value programs](../../properties/reports/julia-values.json), [400 dependent edge programs](../../properties/reports/dependent-edges.json) and [1,280 new inputs](../../properties/reports/julia-40.json) across all 40 families.

From `properties/` with the pinned oracle environment active, use

```sh
python -S conformance.py --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
python audit.py --out /tmp/julia-audit.json --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
python differential.py --replay-all reports/julia-40.json --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
python differential.py --cases 32 --vary-budget --out /tmp/fresh.json --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
```
