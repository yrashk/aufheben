# Elixir implementation notes


**From scratch.** Aufheben independently implements part of the API provided by [mvkvc/hegel-elixir at `82706da4`](https://github.com/mvkvc/hegel-elixir/tree/82706da487e508097b87bebd283b0daf02149ecb).

The BEAM runner keeps active case state in the process dictionary. The generator, stream, reducer and tape modules run locally.

**Source evidence.** The shared test helper is identical. `upstream.sh` fetches selected test bodies for comparison. Weighted Boolean draws extend the API. See the [license](LICENSE.hegel-elixir) and [engine notice](LICENSE.hegel).

**Native entry point.** [`lib/hegel.ex`](lib/hegel.ex) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/8da12d3ca50f36a319562d2f32c2b9157599c36e).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/elixir.json).

**Scope.** Only selected settings and failure paths are implemented.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py elixir --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](lib/hegel/short_deflate.ex) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 128 bytes. Longer bodies and
exceptional code tables use the existing compressor. Exact output there
is still unverified. See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).
