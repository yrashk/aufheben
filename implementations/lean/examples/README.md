# More examples

## Structural choices and replay

```lean
def distinct : Property Unit := do
  let xs ← draw (Gen.uniqueArray (Gen.int 0 3) 2 5)
  assertThat (xs.size >= 2 && xs.size <= 4 && xs.toList.eraseDups == xs.toList)
    "distinct integers"
```

`Gen.uniqueArray` retains first occurrence order. Duplicate retries stay
on the choice tape. `Gen.selectMap` samples positions without replacement
and runs a generator on each selected element before the next selection.
The optional ordered flag restores population order for subsequences.
Exhausted generator filters interrupt the callback. A failed assumption
in the property still counts as a rejection.

## Can a larger number take less space?

Move the highest set bit of a positive integer up by one byte. Its raw
recording grows by one byte. Its compressed recording gets **one byte
smaller**. Try it with the internal codec after building the package.

Save this as `Size.lean` and run `lake env lean Size.lean` in this directory.

```lean
import Hegel.Tape
open Hegel.Internal

def sample : Int := 0x01000100010001000100
def recording (bit : Nat) : ByteArray :=
  encodeRecords #[.integer (sample + sample * 2^8032 + 2^bit)]

#eval [8104, 8112].map fun bit =>
  let raw := recording bit
  (raw.size, (ShortDeflate.compress raw).map ByteArray.size)
```

| Highest bit | Raw bytes | Compressed bytes |
| ---: | ---: | ---: |
| 8,104 | 1,024 | 39 |
| 8,112 | 1,025 | 38 |

Lean prints `[(1024, some 39), (1025, some 38)]`. The compressor chooses
codes for each block from the frequencies of its symbols. An extra byte
can change the codes used elsewhere in the block. These lengths exclude
the format tag and Base64 wrapper.

Why compare the entire recording? Two streams can decode to identical
integers while encoding the compression header differently. The
[31-item example](../Tests.lean) needs a code longer than seven bits before
the encoder redistributes lengths. Changing the tie order can change the
saved bytes even when the property sees the same numbers.

### Dependent integer draws

Two `Gen.int` draws set the bounds for a third. The runner picks a pair
of spans before checking their intervals. Copying one endpoint over the
other can leave just one legal third value. The [native test](../Tests.lean)
checks callbacks 10 and 11 of [F141](https://yrashk.com/aufheben/findings.html#F141).
It also verifies that replay rejects the tape `[0, 0, 1]` since the last
value must be zero. This covers generation and strict replay. General
shrinking for dependent predicates remains open.

### Shrinking and replaying integer list sums

For a variable-length list or a fixed pair, the worker supports a positive
failure threshold on the sum of integers drawn from zero to a common upper
bound. Lean evaluates the sum exactly. Other fixed lengths and signed
element ranges are outside this reducer's scope.

The [native tests](../Tests.lean) check interrupted proposals, the final pair
and a five-element minimum whose sum is four. One regression checks the
164-call trace length and compares the saved failure blob. The self-hosted
property varies size bounds, seeds and thresholds, then replays each
minimum against both the failing predicate and a raised threshold.

### List pass priorities

With seed 1451900 and three examples, the property fails when the sum of
three to five integers in 0 through 3 reaches 9. The [native regression](../Tests.lean)
checks the 198 callbacks, the accepted deletion at callback 131, and the
six proposals that follow. Lean first tries `[3, 0, 3]`. It tries
`[1, 1, 1]` sixth. Both probes pass, so checking only the final minimum
would miss the ordering error.

## Unused text on replay

The [native probes](../Tests.lean) replay a failing flag followed by
a text record containing a surrogate endpoint, 0x110000 or 0xffffffff.
Unused words are opaque. A draw that reaches these records reports an
overrun. A missing byte invalidates the tape even if the property
would fail on the flag.

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
.lake/build/bin/checker <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, set `phases := #[.generate]` in the test settings.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.
