# graph-forced — A forced Boolean has a span but no graph edge

Safety · High confidence · Original Python at 8df6cf15

A forced draw can shift a later sibling's address even when it consumes
no graph edge. Inserting it before or after an ordinary Boolean separates
addressing from mere removal of all forced choices.

## Witness

I used hegeltest 0.6.1 with libhegel 0.53.8, seed 0, one test case,
database disabled, generation only and quiet nondeterminism handling.
Each letter is a separate top-level tc.draw. Use a and b for singleton
integers 3 and 7, T and F for weighted_booleans at 1 and 0, and B for
booleans(). Record each returned value immediately.

Raise ValueError after the first completed callback and IndexError on
every subsequent one. Capture the actual reproducer hint after 32 calls.
I checked the decompressed version 3 header. The ab and aTb graphs
had longest lengths 2 and 3 but both had three nodes. The aBb graph
had four nodes. For each source I also recorded an ordinary tape by
keeping ValueError throughout six calls. Replay each hint with ValueError
after completing the edited layout.

| Source → edit | Graph result | Ordinary result |
|---|---|---|
| ab → aTb | fails [3, True, 7] | stops [3, True] |
| ab → abT | fails [3, 7, True] | fails [3, 7, True] |
| aTb → ab | fails [3, 7] | stops [3] |
| aTb → aFb | fails [3, False, 7] | fails [3, False, 7] |
| aTb → aBb | stops [3] | fails [3, True, 7] |
| aBb → aTBb | stops [3, True] | stops [3, True] |
| aBb → aBTb | fails [3, False, True, 7] | stops [3, False, True] |

Failure took one callback. An interrupted draw gave DidNotReproduce
after 29 graph attempts or four ordinary attempts. Removing the raise
gave the same miss budgets even on complete callbacks. I checked 42
paired edits across the three sources, seven target layouts and two
recording kinds. Compare completed prefixes to distinguish a passing
callback from a divergence.

## Evidence

Pinned [graph.rs lines 86–131](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/graph.rs#L86-L131)
computes addresses before filtering forced nodes. Native test_runner.rs
lines 255–313 separate exact sequence replay from graph walks. The
[assertion scan](../existing-assertions.md) and F376 cover a trailing
draw on a singleton graph. The paired insertions here test the address
of a later Boolean. No native score is implied.
