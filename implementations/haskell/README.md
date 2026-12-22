# Native Haskell scalar subset

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The Cabal package exposes a subset of [Mercury's Zizek API](https://github.com/MercuryTechnologies/zizek/tree/603eec1c70f4f6e1e445cdf0847c6723fd63997e).
The search, randomness, choice tape and property runner execute in Haskell.
The worker uses Aeson, fallback compression uses zlib, and the sampler calls the system
math library for binary64 log2. It needs no Hegel C library or external engine.
See the separate [original baseline](../../baselines/reports/haskell.json)
and [bounded builder comparison](../../baselines/reports/bounded.json).

```haskell
import Data.Function ((&))
import Hegel qualified as H
import Hegel.Gen qualified as G

example :: IO H.Report
example = H.check H.def { H.seed = Just (H.SeedFixed 19) } $ do
  x <- H.forAll (G.word8 & G.min 0 & G.max 255 & G.build)
  H.assume (even x)
  H.assert (x < 17) "threshold"
```

The example needs OverloadedStrings and ImportQualifiedPost. The report
contains the failing draw 18 and a replay token. Pass that token and the
same property to `H.replay`. The token envelope preserves Zizek's version
and hex origin fields. The native version is `aufheben-haskell-0.1`.
Public replay rejects incompatible versions. The worker uses the raw
portable blob interface separately, including prefix consumption.

## Verification

Tested with GHC 9.12.2 on Linux x86-64. Run from this directory

```bash
cabal build exe:check
cabal test --test-show-details=direct
w=$(cabal list-bin exe:check)
"$w" ../../fixtures
```

The four verifier counts are complete runs, callbacks, independent
failure replays and skipped runs. The verifier matched 461 runs,
15,483 callbacks and 134 replays. It skipped 278 other runs. The twelve
Hspec examples include all three unchanged BasicProperties tests and
nine local tests. These cover nested threshold checks, typed bounds,
token round trips, divergence, invalid tapes, exhaustion and the
[F81–F85 regressions](https://yrashk.com/aufheben/findings.html#F81).

With the pinned oracle environment and the same Bash session

```bash
cd ../../properties
python recheck.py reports/{haskell-scalars-second,haskell-scalars-before,bounded-integral-before,erlang-scalars,byte-window,elixir-scalars,clojure-scalars,clojure-int32,ocaml-scalars,ocaml-scalars-before,ocaml-shrink,ocaml-shifted-divisible,ocaml-shifted-divisible-second}.json --worker "$w"
python recheck.py reports/haskell-scalars-third.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family bounded-integral --family integer-byte-window --family integer-tag-window --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family bigint --family shifted-divisible --family mapped-window --family exhausted --family sparse --cases 96 --vary-budget --seed 7722919837561019126 --out /tmp/haskell-scalars.json --worker "$w"
# Deliberate forced-flag corruption, expect exit 1
python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/haskell-control.json --worker "$w"
```

The first three Haskell reports preserve failures on successive seeds
7802091607820194394, 16689611737065845012 and 1237867139032028174.
The [fourth campaign](../../properties/reports/haskell-scalars.json)
matched all 1,536 new programs in 16 families. Mixed replay checked 21
raw and 43 compressed tapes with prefix and malformed controls. The
negative control detected nine mismatches and reduced the first to 0…5.

## Dependent integer draws

After drawing two integers, draw a third from the interval between them.
Generation checks bounds only on the selected pair before copying. It can
repair a later choice if copying an endpoint narrows the interval.
The [native test](test/Spec.hs) checks callbacks ten and eleven and
verifies that replay rejects a stale third choice as `ReplayOverran`.

From `properties/` with the worker above, all 320 fresh programs and the
24 historical cases plus one reduction matched the oracle.

```bash
python differential.py --family dependent --family dependent-compact \
  --family dependent-span --family dependent-edges --family dependent-unsigned \
  --cases 64 --vary-budget --seed 64813590 --out /tmp/dephs151.json --worker "$w"
python recheck.py reports/dependent-compact-before.json --worker "$w"
```

## Scope and attribution

The adapter selects the smallest fitting Int or Word builder, then uses
the additional `G.integer lo hi` for ranges wider than 64 bits. Run
coverage includes booleans, weighted booleans, bounded and wide integers,
affine maps, dependent integer draws and rejection. Mixed tuples have explicit replay coverage.
General shrinking across multiple draws, mutation of collections, floats,
text, recursive and stateful generators, targets, databases, concurrent
properties, multiple failures and rich reporting remain open. Origins
currently group by exception type. Replay runs once. The configured
generation phases support Generate alone and Generate with Shrink.
Stats count local callback outcomes. Full Zizek API and test parity
remain open.

Zizek copyright 2026 jkachmar. Hegel.Replay, Hegel.Internal.Replay,
Hegel.Seed and test/BasicProperties.hs are unchanged files from the
pinned revision. The API declarations follow that project's
[MPL-2.0 license](LICENSE). The test support module supplies a local
adapter for the report subset. See [Hegel](LICENSE.hegel) and
[SunPro](LICENSE.expm1) for algorithm attribution.

## Historical evidence

The first recheck command matched 11,696 generated cases and five
reductions. The third Haskell campaign added 1,536 cases and one
time-limited reduction. All matched after the individual pass fix.
Counts include historical reports with overlapping seeds. The
[findings log](https://yrashk.com/aufheben/findings.html#F85)
also records a smaller independent witness.
