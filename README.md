# Aufheben

It's a central concept in Hegel's philosophy, meaning simultaneously to **preserve, abolish, and elevate**.

Which is almost exactly what we're doing:

- Preserve Hegel's observable semantics.
- Abolish dependence on its reference implementation.
- Elevate its behavior into an independently executable specification.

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
- Julia, Nim and Python directories reserve space for future independent implementations.

The Python recorder requires the pinned reference wheel. The Racket engine
reads no fixtures and calls no reference code.

## Extending the oracle

[Reference-only traces](fixtures/oracle/) cover floats, bytes, Unicode,
permutations, subsequences, unique lists, sets, dictionaries, dependent
generators and filtering. These are targets for future implementations.
From `properties/`, run `python oracle.py --check` to verify the pinned oracle.

## Current conformance work

The [composite generator campaign](properties/reports/composition.json) found
no differences in 400 generated cases after fixes to span selection and
replay. The frozen sample covers nested tuples, lists, sampling, branching,
mapped thresholds and rejection. In particular, equal user-facing values
must also have equal primitive choices. Run `python composition.py --check`
from properties/ to regenerate the sample in memory.
