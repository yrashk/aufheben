# Lua

<!-- manual:2 -->

How do you number the slots on each page of a report? A remainder can
be zero. In a one-based Lua sequence that would leave a row out of the
printed report.

## Set up

Use Lua 5.4 with 64-bit integers and double-precision numbers. The examples
use only the standard library. Start at the checkout root.

```sh
cd implementations/lua
lua -e 'assert(math.maxinteger > 2^53 and 1 + 2^-52 > 1)'
```

## Write a property

Open [examples/slot.lua](examples/slot.lua). Each ten-row page uses slots one through ten.
The calculation should stay in that range across page boundaries.

```lua
local h = require "hegel"

local result = h.check({seed=42, cases=50}, function(tc)
    -- This report numbers its first position one.
    local position = tc:integer(1, 200)
    local slot = (position - 1) % 10 + 1
    return slot >= 1 and slot <= 10
end)

print(result.status, result.values and result.values[1] or "")
```

The callback receives a fresh case on every trial. Return true to accept
the result. By default, returning false stops the search and saves the first failure.
For a deterministic property with one bounded integer draw, add
`shrink=true` to the options to search for a simpler failing input.
Keep both bounds within 2⁶² − 1 of the legal value closest to zero.
The runner calls your property again to confirm the failure, try simpler
values and replay the final recording. The case count limits generation.

## Run it

```sh
lua examples/slot.lua
```

Expect `pass` after 50 successful trials. The first trial uses the legal
value closest to zero, here one. Subsequent trials use the seeded stream.

## See it fail

Remove the final `+ 1` from the slot calculation and run the command again.
It prints `fail` and `1`. Position one now maps to slot zero. Restore the
addition.

## Try it yourself

Change the lower bound to zero. Will the range check notice that there is
no row zero? Add a check that the first row of each page maps to slot one.

Use `tc:list(1, 4, function(c) return c:integer(1, 10) end)` to draw a
list of one to four slots. The callback must return a non-nil value.
Equal size bounds give a fixed length. For a variable list of slots
drawn from zero through ten, set `shrink=true` in the options to
`h.check` to search for a shorter failing list and smaller elements.
This also works for a fixed pair. Return `"reject"` to discard an
input without counting it toward the case budget.

## Test a function

Open [examples/pages.lua](examples/pages.lua). Enough pages must fit every row. Taking away
one page must leave at least one row without a slot.

```lua
local h = require "hegel"

local function pages(rows)
    return (rows + 9) // 10
end

local function fits(tc)
    -- Exclude empty reports so every case needs at least one page.
    local rows = tc:integer(1, 1000)
    local n = pages(rows)
    return 10 * (n - 1) < rows and rows <= 10 * n
end

local result = h.check({seed=42, cases=50}, fits)
print(result.status, result.blob or "")
```

```sh
lua examples/pages.lua
```

Expect `pass`. Replace `(rows + 9) // 10` with `rows // 10`. The first row
needs one page but the function allocates zero. The program prints `fail`
and a recording of the input.

## What could still pass?

A fractional result such as `rows / 10` satisfies both inequalities even
though a report cannot have half a page. Require `math.type(n) == "integer"`
as well. Decide separately whether an empty report needs a cover page.

## Repeat a failure

Replace the last two lines in `examples/pages.lua` with
`print(h.replay("AAEAAAAACgEAAAAB", fits).verdict)`. Run `lua examples/pages.lua`.
The recording supplies exactly one row, so the broken function prints
`fail`. Restore the rounding adjustment and it prints `pass`. Return to
the original two lines to search across all 50 trials again.

Use `tc:float{width=32}` in a check or replay callback to draw a
single-precision value. For a bounded draw, try
`tc:float{width=32, lo=1, hi=1+2^-23}`. Only two single-precision values
fit. The recording stores the value before rounding, so making the
upper bound smaller may invalidate a recording even if the callback
saw one. Use `width=64` to keep double precision. Both bounds must fit
the chosen precision exactly.

For a property with one bounded float draw, try
`h.check({seed=0,cases=1,shrink=true},positive)` where `positive` returns
`tc:float{width=32,lo=0,hi=1} == 0`. The reduced failure is one.
Replay its blob after also allowing one. The old failure now passes.
Run the search again and the reduced failure is one half. A simpler
float can be larger than the first failing value.

**API gap** Shrinking multiple choices involving floats, nonfinite choices and raw magnitudes at or above 2⁵³ is unavailable. Leave `shrink` off for these cases and save the first failure.
