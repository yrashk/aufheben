# database-reuse — A displaced failure can return after the primary passes

Safety · High confidence · Pinned Python original · Discovery at 20a85a84

Always check ordered callbacks and the outcome of each run against the
changed predicate. A passing primary must leave room for a secondary
failure. Once a saved choice passes and is deleted, reuse alone must
leave the callback untouched on the next run.

Use a fresh temporary directory, hegeltest 0.6.1 with libhegel 0.53.8,
and the same assertion site in every `hegel.run`. Record
`x = tc.draw(g.integers(lo, hi))` before `assert x < t`. Supply
`database=str(directory)`, `database_key`, `seed`, `test_cases` and
the indicated phases. No explicit blob. With k = 2, seed 0 and budget 1
I observed the following sequence. Failure means `AssertionError`.

| Step | Key | Phases | Bounds | t | Callback values | Outcome |
|---|---|---|---|---|---|---|
| store | A | generate | k…k | k | k six times | failure |
| aligned | A | reuse, shrink | 0…k | 1 | k, k | failure |
| replace | A | reuse, shrink | 0…1 | 1 | 1, 1, 0, 1 | failure |
| isolate | B | reuse | 0…k | k | none | return |
| revive | A | reuse | 0…k | k | 1, k, k | failure |
| repeat | A | reuse | 0…k | k | k, k | failure |
| clear | A | reuse | 0…k | k + 1 | k | return |
| empty | A | reuse | 0…k | 1 | none | return |

I also observed this pattern for (k, seed, budget) of (2, 13, 2),
(127, 101, 7) and (1000, 12, 11). Keeping just one displaced value
avoids random selection among secondary candidates.

## Falsification

After replace, I copied only the A key and its serialized 1 to a new
directory. Revive returned after [1]. The intact directory containing
A.secondary and its serialized 2 failed with [1, 2, 2]. This isolates
secondary recovery from fresh generation. Directory filenames are
outside the portable assertion.

## Evidence

At [d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f),
`libhegel/src/native/test_runner.rs:420–457,475–488,522–553` selects
secondary entries, checks alignment and removes misses. Lines 773–887
skip shrinking for aligned replay. Lines 1018–1038 save live choices
and displace prior primary entries. The pinned Python
`frontends/python/tests/test_runner.py:886–900` checks persistence and
`frontends/python/tests/hypothesis_port/cover/test_phases.py:89–109`
checks saving without reuse. Neither follows the displaced value through
revival and deletion. The [assertion scan](../existing-assertions.md)
and CONFORMANCE.md line 5046 leave database replay unscored. This
probe makes no claim about native ports or nondeterministic failures.

Open questions — None.
