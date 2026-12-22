# Adapted Elixir generators

Use Elixir 1.19.7 on OTP 28.5.0.9. Run the two projects in separate BEAM
processes since both expose Hegel.Generators. From this directory run

```sh
mix compile --warnings-as-errors
mix test
./worker.sh ../../../fixtures
```

The verifier matched 602 runs, 20,473 callbacks and 198 blob replays.
It skipped 137 runs. The 25 tests include 12 selected upstream tests and
thirteen shared native tests. The [mixed tuple campaign](../../../properties/README.md#elixir-mixed-tuples)
covers both frontends and Racket.

```elixir
alias Hegel.{Generators, TestCase}
pair = Generators.tuple([Generators.sampled_from([:a, :b]), Generators.integer()])
Hegel.test!(fn tc ->
  {key, n} = TestCase.draw!(tc, pair)
  true = key in [:a, :b] and is_integer(n)
end, seed: 7)
```

The engine tracks scalar positions inside tuples. The upstream span wrapper
executes its callback without maintaining a full tree of nested spans.
General multi-choice shrinking, nested lists, state machines,
pools, float and string generators, database settings and multiple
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
Larger required minima, nested collections and other predicates remain
unverified.
