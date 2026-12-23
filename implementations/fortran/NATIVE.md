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

## Rounding far from zero

Seed 16633418762892719438 and budget 32 expose a one-ULP difference
on callback 13 in [the native test](tests.f90). In the interval
[72057594037927934, 1152921504606846979], the initial version used
a quotient of natural logarithms and subtracted one after exponentiation.
It drew 208145950648348576. Using the corresponding system `log2` and
`expm1` functions recovered the reference value 208145950648348608.
The native test guards that specific draw. The [differential command](README.md)
also matched 192 fresh histories over eight scalar families with
hegeltest 0.6.1 and libhegel 0.53.8.

## Tuple generation

[The product module](products.f90) parses the nesting once and records
a sequence of leaf constraints and a layout. Each callback uses one
case for all leaves. The reported draw follows that layout and the
choice nodes remain flat. [Native tests](tests.f90) compare a nested
product with and without a forced prefix, including the next integer
draw to detect any change to the random stream.

## Copying repeated Boolean spans

The [scheduler](products.f90) groups spans by generator shape in order
of first appearance, following [the Prolog model](../prolog/products.pl).
The first probability must agree before selecting a donor. It compares
the proposed tape with prior observations before restoring any forced
fields. A copied callback still advances the parent by one child stream.

The [test](tests.f90) at seed 1 and budget 12 draws two pairs, each
starting with a fair flag. The second fields are forced false and true
respectively. Callback ten returns `[[false,false],[true,true]]`.
Copying the first pair at callback eleven yields
`[[false,false],[false,true]]`, retaining the required last flag.

## Copying mixed pairs

Integer and Boolean leaves have distinct span groups. For a repeated
tuple, the first leaf must have matching constraints. Later fields may
need repair. An out-of-range integer becomes the neighbor of the valid
value closest to zero, preferring the positive direction. A singleton
keeps its only value.

The [regression](tests.f90) uses seed 1 and budget 12 with two fair flags,
each followed by an integer. The intervals are [−5, −3] and [8, 10].
Case ten gives `[[false,-4],[true,10]]`. Copying the first pair onto the
second gives `[[false,-4],[false,9]]` at case eleven. The final draw is
`[[true,-4],[true,10]]`. The worker matched all 128 mixed histories
alongside the 480 Boolean histories.
