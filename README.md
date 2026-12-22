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

The [portable fixtures](fixtures/README.md) and [worker protocol](properties/README.md)
define the same checks for every language. No native implementation sets
the expected results for another. Each engine runs in its own language
without calling the reference core. Its verifier reads the fixtures.

## Native implementations

Choose a language for build instructions, standalone tests, self-hosted
properties and current limits. The [port inventory](implementations/PORTS.md)
tracks the upstream APIs, including both Ruby and both Swift projects.

| | | | |
| --- | --- | --- | --- |
| [C++](implementations/cpp/) | [C#](implementations/csharp/) | [Clojure](implementations/clojure/) | [Elixir](implementations/elixir/) |
| [Erlang](implementations/erlang/) | [F#](implementations/fsharp/) | [Go](implementations/go/) | [Haskell](implementations/haskell/) |
| [Java](implementations/java/) | [Julia](implementations/julia/) | [Lean](implementations/lean/) | [Nim](implementations/nim/) |
| [OCaml](implementations/ocaml/) | [Odin](implementations/odin/) | [Python](implementations/python/) | [Racket](implementations/racket/) |
| [Ruby](implementations/ruby/) | [Rust](implementations/rust/) | [Swift](implementations/swift/) | [TypeScript](implementations/typescript/) |

## Check an implementation

Build your chosen worker as described in its directory. From the repository
root, pass its command to `test.sh`. The shared runner uses only Python's
standard library and compares the worker against the frozen traces offline.
For example, each of these commands runs the same suite.

```sh
sh test.sh julia --project=implementations/julia implementations/julia/worker.jl
sh test.sh implementations/nim/build/worker
sh test.sh python3 -S implementations/python/worker.py
sh test.sh racket implementations/racket/worker.rkt
```

For a language-only check, use the standalone verifier in the implementation's
directory. The [coverage matrix](CONFORMANCE.md) records which behaviors have
been tested on each path. Matching a finite corpus leaves room for differences
on unseen programs.

## Generate new programs

Fresh campaigns use the pinned Rust-backed Python oracle. Choose the same
worker command as above and put it last. This example generates 40 programs
and seeds, then checks a second implementation on those exact inputs.

```sh
python3.12 -m venv properties/.venv
. properties/.venv/bin/activate
python -m pip install -r properties/requirements.txt
python properties/differential.py --family list --cases 40 --out campaign.json \
  --worker python -S implementations/python/worker.py
python properties/differential.py --replay-all campaign.json \
  --worker implementations/nim/build/worker
```

The [differential testing guide](properties/DIFFERENTIAL.md) explains how to
reproduce and shrink discrepancies. The [properties directory](properties/)
contains the oracle, generators and reports for 140 default families and
additional opt-in campaigns. The [original binding baselines](baselines/README.md)
run unmodified upstream projects with their Rust dependencies separately
to distinguish frontend behavior from native engine differences.
