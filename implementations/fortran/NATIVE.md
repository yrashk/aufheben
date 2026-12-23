# Fortran implementation notes

**From scratch.** No Fortran frontend appears in the pinned upstream inventory.
The [module](aufheben.f90) implements the runner, stream splitting,
case-specific gamma weights, probability thresholds, bounded integer
distribution and landmark pools in Fortran. Its only foreign calls are the
system math functions `log2` and `expm1`. There is no link to Hegel or to
a different port.

Sampling follows Hegel 0.53.8 as described by
[the project's Python sampler](../python/hegel/randomness.py). See
[Hegel attribution](LICENSE.hegel). The mantissa and tail calculations
depend on binary64 rounding and the system math library. The
[guide](README.md) gives build commands and the current scope.
