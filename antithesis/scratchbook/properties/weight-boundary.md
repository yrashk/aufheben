# weight-boundary — Shrinking changes the index behind the same integer

Safety · high confidence · original Python at 31a1b3b9.

The pinned [integer API](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/numeric.py#L74)
has no weights argument. Scope this check to integer multiplicity in
`sampled_from`. Its [draw](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/combinators.py#L97-L105)
uses an integer index. No assumption about uniform probabilities is required.
The retained `implementations/python/tests/test_generators_combinators.py:50–58`
checks membership and shrinking to the first element. Equal values at
distinct indices can hide a change in the recorded choice.

Verified with isolated hegeltest 0.6.1 and libhegel 0.53.8. Draw from
`[0,7,7]`, raise `ValueError(x)` on 7 and capture the reproducer argument.
Use seed 0, eight cases, database disabled and `print_blob=True`. Generation
alone delivers 0 then six 7s and records index 2 (`AAEAAAAACgEAAAAC`).
Adding shrink appends 0, 7, 7 and records index 1 (`AAEAAAAACgEAAAAB`).
Seed 1 has identical visible runs but records index 1 in both.

Replay each seed-zero blob with generation enabled. Log callback entry
before drawing so an interrupted draw is distinguishable from a miss.

| Elements | Fail on | Index 2 | Index 1 |
| --- | --- | --- | --- |
| 0, 7, 7 | 7 | 7 once, failure | 7 once, failure |
| 0, 7, 9 | 7 | 9 four times, miss | 7 once, failure |
| 0, 7, 9 | 9 | 9 once, failure | 7 four times, miss |
| 0, 7 | 7 | four entries, no completed draw, miss | 7 once, failure |

Every miss raised `DidNotReproduce`. Replacing a recorded index with the
first position of its delivered value would preserve the original failure
and lose the distinct index-2 outcomes. Native coverage remains open.
