# Maintaining Lua

Tested with Lua 5.4.8 on Linux x86-64. Use a standard 64-bit Lua build.
Only the protocol tools need [dkjson 2.8](https://dkolf.de/dkjson-lua/).
The last command uses the pinned Python oracle environment.

```sh
cd implementations/lua
lua test.lua
lua verify.lua
lua examples/slot.lua
lua examples/pages.lua
lua examples/mirror.lua
sed 's/% 10 + 1/% 10/' examples/slot.lua | lua -
sed 's/(rows + 9)/rows/' examples/pages.lua | lua -
sed 's/n + 1 - i/n - i/' examples/mirror.lua | lua -
PYTHONPATH=../../properties python compare.py
```

All three programs pass. The changes produce failures at position one,
one row and the pair (1, 1). The public runner stops at the first failure.
It replays uncompressed integer and Boolean choices and drops unused
suffixes. Callback exceptions propagate. Shrinking, compressed recordings,
nested span mutation and narrow tail sampling remain open. The runner tries
five equal-domain copy mutations after ten passing cases. The span groups
are limited to single primitive positions. The protocol handles tagged
unsigned seeds and signed 64-bit integer bounds. Affine arithmetic uses
Lua's fixed-width integer operations.

Run `lua implementations/lua/worker.lua` from the root. Errors identify
unsupported requests, including searches requiring shrink traces.
The comparison checks 15 programs at budgets 1, 2, 9 and 10 against the
pinned engine. All 60 traces matched. Two further regression searches check a probability
near one at budget one and a dependent draw on the eleventh trial. Both
matched, including the full-precision probability and unsigned seed. It also checks four recorded integer
failures before and after raising the threshold. The eight replays matched
the expected witnesses, verdicts and blobs. These checks cover scalar
integers, Booleans, weighted Booleans, filters, rejection exhaustion,
constants, sampling, affine transforms, dependent draws, branches, tuples
and counted packets. They leave longer compound searches and other
program families unverified.

The standalone checker reads `fixtures.json` and `extra.json`. It compares
232 passing integer and Boolean traces and 116 final integer failure
events and blobs. It skips 174 list and dependent runs. The replay
comparisons do not check the search that found each failure.
The copy pass follows the order of [Julia's generation loop](../julia/src/generation.jl).
The wide-tail calculation uses [SunPro's polynomial](LICENSE.expm1)
to preserve low bits when rounding large choices.
