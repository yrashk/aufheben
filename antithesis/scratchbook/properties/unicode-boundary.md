# unicode-boundary — Shrinking preserves a decomposed accent

Safety · High confidence · Python original at 31a1b3b9

Test scalar preservation by deliberately asserting every generated string
is NFC. The generator must expose the decomposed spelling to the callback.
A repaired predicate and an incompatible alphabet both miss the failure,
but only the former completes the draw.

## Witness

I used hegeltest 0.6.1, libhegel 0.53.8, Python 3.12 and Unicode 15.0.0.
Call `hegel.run` with seed 0, test_cases 2, database `""`, phases generate
and shrink, print_blob enabled and a reproducer capturing its argument.

```python
alphabet = dict(min_codepoint=0x2ff, max_codepoint=0x301,
                categories=["M"], exclude_characters="\u0300",
                include_characters="eé")
s = tc.draw(g.text(max_size=3, **alphabet))
assert unicodedata.normalize("NFC", s) == s
```

U+02FF is a modifier symbol (Sk). Removing U+0300 leaves the mark
U+0301. Explicit inclusion adds e and é outside the range. Replacing
the keyword filters with `alphabet="é\u0301e"` gave the same callback
sequence and blob. Write M for U+0301. The exact draws were the empty
string, six copies of eeM, then empty, e, ee, eM, M, eé and eM.
Enumerating all 13 strings of length 0–2 over these three scalars
independently identified eM as the unique shortest non-NFC string.

Replay `AAEAAAAEAgAAAGUAAAABAwAA` with `reproduce_blob`.
Count callback entries before the draw and completions immediately after.

| Change | Entries | Completed draws | Outcome |
|---|---:|---:|---|
| Maximum 2 | 1 | 1 × eM | AssertionError |
| Maximum 2 and assert s != "é" | 4 | 4 × eM | DidNotReproduce |
| Maximum 1 and assert False | 4 | 0 | DidNotReproduce |
| Alphabet "eé", maximum 3 and assert False | 4 | 0 | DidNotReproduce |

The two alphabet forms matched at seeds 0, 2, 3 and 4 with budgets 2
and 20. Seeds 2, 3 and 4 passed at budget 2. At budget 20 all four
shrank to eM. Normalizing immediately after drawing in the seed-zero
two-case control yielded empty then eé and lost the failure.

## Evidence

At [d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f),
`frontends/python/hegel/generators/strings.py:221–255,277–307,358–379`
describes both routes. `libhegel/src/native/test_runner.rs:233–275`
explains exact replay. Pinned `frontends/python/tests/test_generators_strings.py:24–83`
checks categories, ranges and simple shrink targets.
`properties/alphabet_equivalence.py:10–31` checks ordering and duplication.
The [assertion scan](../existing-assertions.md) and CONFORMANCE.md line 40
leave their interaction with shrinking and changed constraints open.
This probe supplies no native score.

Open questions — None.
