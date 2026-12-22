# Adapted Elixir generators

Use Elixir 1.19.7 on OTP 28.5.0.9. Run the two projects in separate BEAM
processes since both expose Hegel.Generators. From this directory run

```sh
mix compile --warnings-as-errors
mix test
./worker.sh ../../../fixtures
```

The verifier matched 538 runs, 17,862 callbacks and 134 blob replays.
It skipped 201 runs. The 22 tests include 12 selected upstream tests and
ten shared native tests. The [mixed tuple campaign](../../../properties/README.md#elixir-mixed-tuples)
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
passing callback when the threshold increases. Generating the complete
shrink trace for list sum failures remains open.
