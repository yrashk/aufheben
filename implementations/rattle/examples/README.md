# More examples

## What the contracts say

Rounding a generated value can take its offset just outside a legal range. The [contract](../src/lib.rt) for `cap_offset` requires the returned offset to stay within the span, preserve every legal offset and map an overshoot to the last legal value. During replay, clipping an invalid offset would conceal a mismatch. The separate `contains_offset` contract specifies the exact accept and reject cases. For absolute integer choices, `replay_integer` specifies identity inside the inclusive interval and rejection below, above or on reversed bounds. The `simplest` clauses specify projection of zero for ordered endpoints. These functions are marked `#[total]`, asking the checker to establish termination and freedom from panics. The [proof module](../proofs/Lib.antt) selects Rattle's default automation.

The first clause bounds the result. The next two specify which value to return on either side of the boundary.

```rattle
#[total]
pub fn cap_offset(offset: u32, span: u32) -> u32
    ensures { (result ≤ span) × (offset ≤ span → result ≡ offset) × (span < offset → result ≡ span) }
{
    if span < offset { span } else { offset }
}
```
