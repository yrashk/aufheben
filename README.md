# Aufheben

It's a central concept in Hegel's philosophy, meaning simultaneously to **preserve, abolish, and elevate**.

Which is almost exactly what we're doing:

- Preserve Hegel's observable semantics.
- Abolish dependence on its reference implementation.
- Elevate its behavior into an independently executable specification.

[Conformance findings](FINDINGS.md) collect reproducible differences between the original bindings, the Rust-backed oracle and native ports.

## How it works

[Hegel](https://hegel.dev/) generates test programs and seeds. We run each
program against the Rust core through its Python frontend and against an
independent engine. We compare every recorded choice, rejection, shrink
attempt and final failure. When they disagree, Hegel shrinks the program
and seed draw to produce a smaller regression test.

The first implementation is [pure Racket](implementations/racket/README.md).
It covers a subset of Hegel. Agreement on a finite corpus leaves room for
differences on unseen programs.

## Run without Rust or Python

Install Racket (tested on 64-bit Racket CS 8.16) and run from the repository root.

```sh
sh test.sh
```

This validates the frozen traces, compares independently generated runs and
executes Racket's self-hosted properties.

## Generate new programs

With Python 3.12 and Racket on PATH, run the following commands.

```sh
cd properties
python3.12 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt
python -m unittest -v
python differential.py --cases 40 --out campaign.json
```

See the [differential testing guide](properties/DIFFERENTIAL.md) for replay,
shrinking and historical results.

## Repository layout

- [properties/](properties/) holds the reference recorder, differential tests and reports.
- [fixtures/](fixtures/) holds portable JSON traces, including reduced regressions.
- [implementations/racket/](implementations/racket/) holds the independent engine and verifier.
- [Python](implementations/python/) has a native engine and partial frontend support. The [inventory](implementations/PORTS.md) tracks all target projects.
- [Nim](implementations/nim/) includes a typed generator API, standalone verifier and JSON-lines worker.
- [Rust](implementations/rust/) supports scalar generation, single-integer shrinking, failure replay and a standalone verifier without hegeltest-c.
- [Julia](implementations/julia/) provides a native package, verifier and JSON-lines worker.
- [Go](implementations/go/) adapts the upstream frontend to a native engine.
- [TypeScript](implementations/typescript/) runs the portable worker and verifier in Node.
- [Ruby](implementations/ruby/) shares a pure Ruby engine between two separate API subsets.
- [C#](implementations/csharp/) provides a .NET 8 library, standalone verifier and worker.
- [F#](implementations/fsharp/) covers all frozen runs, including floats, Unicode, recursive trees and failure replay.
- [C++](implementations/cpp/) matches the frozen corpus, including recursive trees, mixed records and failure replay.
- [Java](implementations/java/) supports Boolean and integer generators, nested collections, recursive trees, tuples, UUIDs, IP addresses, binary arrays, Unicode text, integer and list shrinking, and replay on Java 21.
- [Lean](implementations/lean/) covers arbitrary-precision integer choices, counted draws, registered properties and scalar shrinking.
- [Odin](implementations/odin/) and [both Swift APIs](implementations/swift/) support scalar generation and replay.
- The [port inventory](implementations/PORTS.md) links the other frontends and their current limits.

The Python recorder requires the pinned reference wheel. The Racket engine
reads no fixtures and calls no reference code.

## Extending the oracle

The [value campaign](properties/reports/values.json) compares ten families
against Racket. All 1,000 generated programs and seeds matched. The standalone
suite checks another 45 frozen runs, including interrupted draws. The [float campaign](properties/reports/floats.json) adds 1,000 comparisons
across both widths, with 20 frozen runs covering exceptional values. From `properties/`, run `python oracle.py --check`
to verify the value and float corpora against the pinned oracle.

The [coverage matrix and porting gate](CONFORMANCE.md) records results
for 121 default families, opt-in large-integer campaigns and remaining gaps. The [worker protocol](properties/README.md)
lets new implementations run the same frozen and generated comparisons.

## Current conformance work

[Original Rust-backed binding baselines](baselines/README.md) track exact matches, frontend differences and coverage gaps separately from native ports.

The [composite generator campaign](properties/reports/composition.json) found
no differences in 400 generated cases after fixes to span selection and
replay. The frozen sample covers nested tuples, lists, sampling, branching,
mapped thresholds and rejection. In particular, equal user-facing values
must also have equal primitive choices. Run `python composition.py --check`
from properties/ to regenerate the sample in memory.
