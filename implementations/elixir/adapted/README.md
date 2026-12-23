# Adapted Elixir generators

## Draw a tagged value

Combine a key from a short list with an integer in a single generator. Match
the pair inside the test.

[Choose the Mix project](#choose-the-mix-project)

```elixir
alias Hegel.{Generators, TestCase}
pair = Generators.tuple([Generators.sampled_from([:a, :b]), Generators.integer()])
Hegel.test!(fn tc ->
  {key, n} = TestCase.draw!(tc, pair)
  true = key in [:a, :b] and is_integer(n)
end, seed: 7)
```

### What to expect

Both tags are valid. Remove one from the membership check to turn that tag
into a counterexample.

---

## Choose the Mix project

Use Elixir 1.19.7 on OTP 28.5.0.9. Run the two projects in separate BEAM
processes since both expose Hegel.Generators. From this directory run

```sh
mix compile --warnings-as-errors
mix test
./worker.sh ../../../fixtures
```

The verifier matched 739 runs, 25,261 callbacks and 198 blob replays
with no skips. The 63 tests include 13 selected upstream tests and
50 shared native tests. The selected finite-float test covers exclusive
endpoints, a one-sided interval and the default generator. The [mixed tuple campaign](../../../properties/README.md#elixir-mixed-tuples)
covers both frontends and Racket.

The engine records nested spans and can copy compatible groups of choices.
General multi-choice shrinking, arbitrary recursive generators, state machines,
pools, float generators, database settings and multiple
failures remain open. Weighted Boolean draws are a local extension.

## Bounded sequence coverage

The [bounded list checks](../../../properties/README.md#bounded-lists-and-replay-on-the-beam) cover integer elements, booleans
and samples. Fixed sizes consume no length choice. Variable sizes record
continuation choices, including forced decisions at both limits.
The worker can independently replay a list sum failure and report a
passing callback when the threshold increases.

## Fixed integer pairs

For a list of exactly two integers in the same range from zero to an
inclusive upper bound, the reducer tries both individual and coordinated
changes. The [fixed pair campaign](../../../properties/README.md#fixed-pair-reduction-on-the-beam)
compares every probe, including truncated candidates and moves that
preserve the failure but are ineligible for acceptance. Tests cover
sum thresholds. Other predicates and arbitrary multi-choice failures
still need separate checks.

## Variable-length integer lists

For a single list with integer bounds 0 to H, the reducer can remove
entries, lower repeated values together and redistribute a sum between
elements. The [variable-length campaign](../../../properties/README.md#variable-list-reduction-on-the-beam)
covers list minima of zero, one and two, including thresholds that need
four nonzero elements. It compares interrupted callbacks as well as
accepted candidates, final choices, failure blobs and independent replays.
The [saved list checks](../README.md#shrink-order-after-a-deletion) also exercise
larger required minima. Nested reductions and general predicates remain open.

See the [shared collection examples](../README.md#nested-choices) and
[branch selector checks](../../../properties/README.md#nested-choices-and-branch-selectors).

## Binary trees

The local `Generators.tree/2` extension delegates to the same BEAM
engine as the independent Elixir frontend. See the [generator example
and comparisons](../README.md#binary-trees). The shared tests
include failure replay and rejection of malformed tree tapes.

### Counted integer draws

Try the [receipt example](../README.md#sum-the-two-prices) to replay a sum check.

The adaptation runs the shared [counted draw helper](../README.md#counted-integer-draws)
through this project's own `Hegel.Generators.integer/1`. The count and
each element are separate calls. The shared reducer reruns the property
for shorter sequences, generated continuations and changes to duplicate
elements. See the linked guide for supported predicates and test commands.

The adapted frontend also exposes the [local IP and UUID generators](../README.md#ip-addresses-and-uuids)
through Hegel.Generators. It loads the shared native code with its
own generator struct and runs the same three address tests.

The adapted module exposes the shared local [binary, text and character
generators](../README.md#byte-strings-and-unicode-scalars). Their limits count
bytes for binaries and Unicode scalar values for text.
The adapted frontend runs the same typed replay checks, including
incompatible choice tags and changed alphabets.

The adapted frontend supports [cloned streams](../README.md#cloned-streams)
through the shared `TestCase.clone/1` extension. It uses its own generators
for the child draws and runs the same scalar, pair and sibling shrink
and replay checks. See the [paired and sibling checks](../README.md#integer-pairs-and-siblings)
for supported shapes and reproduction commands.
