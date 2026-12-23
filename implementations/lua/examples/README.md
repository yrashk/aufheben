# More examples

## Can you reverse a position twice?

<!-- example:dependent-index:2 -->

### Motivation

A character position is meaningful only relative to the length of the
line. Choosing both independently wastes trials on impossible positions.
Draw the length first and use it to constrain the second draw.

### The property

Reflecting a valid position must yield another valid position. Reflecting
the result in the same line must recover the original position.

### Implementation

Open [examples/mirror.lua](mirror.lua). The lower bound excludes empty lines because
they have no valid positions.

```lua
local h = require "hegel"

local function mirror(i, n)
    return n + 1 - i
end

local result = h.check({seed=7, cases=100}, function(tc)
    local n = tc:integer(1, 50)
    -- Lua starts at one. Draw the last position as well as the first.
    local i = tc:integer(1, n)
    local j = mirror(i, n)
    return j >= 1 and j <= n and mirror(j, n) == i
end)

print(result.status)
if result.values then print(table.concat(result.values, ", ")) end
```

### Run it

Run from the same directory as the first example. Expect `pass` after
100 trials.

```sh
lua examples/mirror.lua
```

### Break it

Try `return n - i` inside `mirror` and run again. The program prints
`fail` followed by `1, 1`, the line length and the position.

### Understand the result

On a one-character line the broken function maps one to zero. Applying
it twice still recovers one. The range check catches the off-by-one
error that the round trip alone misses. Restore the addition.

### Explore further

Replace the function body with `return i`. Both checks still pass.
Strengthen the law by requiring the distances from opposite ends to
match, so `i - 1 == n - j`.
