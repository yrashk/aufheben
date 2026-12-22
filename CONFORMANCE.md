# Conformance and porting gate

The target is the observable behavior of hegeltest 0.6.1 with libhegel 0.53.8
under the settings in each corpus. Keep the oracle isolated from each
implementation. Give workers only a program, a seed and a case budget.
Compare every call in order, including partial choices, constraints, forced
flags, verdicts, phases, final result and replay blob where present.

## Racket coverage

| Programs | Evidence | Scope still open |
| --- | --- | --- |
| Case budgets | [1,560 generated inputs](properties/reports/budgets.json) across 26 families, 12 frozen budgets from 1 to 64 | Larger budgets and exhaustion |
| Bounded integers, booleans, dependent bounds, lists | Frozen, differential and self-hosted | Unbounded and weighted integers |
| Integer and affine thresholds, even-only assumptions, list sums | Exact shrink attempts and blob replay on covered predicates | General predicates and composite failure replay |
| Tuples, samples, constants, branches, nested sequences | Generated compositions and frozen traces | Arbitrary nesting across all families |
| Weighted booleans, bytes and Unicode | Frozen and differential, including fixed sizes and forced probabilities | Empty alphabets, general Unicode categories, shrinking |
| Permutations, subsequences, dictionaries | Frozen and differential | Keys beyond finite string domains, values beyond flags |
| Unique lists and sets | Integer elements, duplicate retries and interruptions | Other element types, custom equality |
| Filter and flat map | Divisibility rejection and dependent flag counts | Arbitrary generator callbacks |
| Floats | [1,000 generated inputs](properties/reports/floats.json), both widths, unbounded or paired integer endpoints, raw choices and returned bits | One-sided and fractional bounds, nested floats, shrinking |

## When to start porting

1. Exercise exhaustion and
   expand failure, rejection and replay coverage.
2. Run the standalone corpus, self-hosted properties and deliberately broken
   controls. Reproduce the fixtures against pinned Hegel. Replay historical
   witnesses, including any new ones discovered during differential testing.
3. Run independent fresh campaigns for every claimed family. Save seeds,
   counts and minimized differences. Investigate any mismatches before
   promoting a family. Record known limitations and review remaining gaps.
4. Once that evidence supports broad Racket compatibility, set a separate
   porting goal. Apply the same gate to each implementation, including a
   clean run with no reference library installed.

## Next goal

Inventory the official Rust, Python, Go, C++, TypeScript, Java, OCaml, C#
and F# APIs and the community Clojure, Elixir, Erlang, Haskell, Lean, Odin,
Ruby and Swift bindings. Track both Ruby and both Swift projects separately.
Record upstream revision, license, attribution, API and test coverage for
each. Keep ports here under `implementations/`. Preserve compatible public
APIs and implement the engine in each host language, including independent
Rust code for the Rust frontend. Add idiomatic Julia and Nim implementations.
Keep the shared specification and witnesses portable across all ports.
