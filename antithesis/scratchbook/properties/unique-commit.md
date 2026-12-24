# unique-commit — A rejected item leaves both projection keys available

Safety · High confidence · Original Python at d347243f

A tuple of key functions requires each key to be unique among accepted
items. Evaluate both functions in order, even when the first collides.
Use the next draw to check precisely how many candidates were consumed.

## Witness

I replayed `AXicY2UAAi5GBjjFBKEYIRQzVA4ABYQAQw==` from
`properties/list_prefix.py:40–47` with hegeltest 0.6.1, libhegel 0.53.8,
seed 0, one test case and database disabled. The integers are 0, 2, 1,
3, 0. Draw `lists(integers(0,3), min_size=2, max_size=2, unique_by=keys)`,
then y from integers(0,3). Log every key invocation before returning
`a(x) = x >> 1` or `b(x) = x & 1`.

| keys | Candidates | List | y |
|---|---|---|---|
| (a, b) | 0, 2, 1, 3 | [0, 3] | 0 |
| (b, a) | 0, 2, 1, 3 | [0, 3] | 0 |
| lambda x returning (a(x), b(x)) | 0, 2 | [0, 2] | 1 |
| a | 0, 2 | [0, 2] | 1 |
| b | 0, 2, 1 | [0, 1] | 3 |

Two collides on the low bit and one on the high bit. Three needs the
unused high bit from two and the unused low bit from one. Changing
`assert y != 0` to `assert y != 1` exchanges the tuple and composite
outcomes. Failure takes one callback. A miss gives DidNotReproduce
after four complete attempts. The reduced tape 0, 2, 3, 1
(`AXicY2EAAi5GBjjFBKGYIRQjAAOpADc=`) isolates rejection on b.

## Controls and scope

I simulated premature commitment in a by remembering every visited high
bit and mapping repeats to 0, resetting per attempt. On the five-value
witness, three now collides. All four attempts visit the final zero as
a candidate and neither draw returns. This distinguishes missing draws
from a repaired assertion.

For all tapes `(u, u^m, u^(m^3), u^3, suffix)` with u and suffix in
0…3 and m in {1, 2}, I checked all five projections and predicates
failing at the predicted suffix or its low-bit flip. Across 320 runs
the call order, lists, suffixes and retry counts matched the bit model.
Only the bitwise complement of u changes both bits.

Pinned [collections.py lines 178–209](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/collections.py#L178-L209)
updates the sets after all keys pass. Python test_generators_collections.py
lines 21–30 and 138–145 check single keys. The [assertion scan](../existing-assertions.md)
and properties/differential.py lines 905–923 cover ordinary uniqueness
pressure. This probe adds separate projections and makes no native claim.

Open questions — None.
