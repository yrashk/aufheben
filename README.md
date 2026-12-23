# Aufheben

It's a central concept in Hegel's philosophy, meaning simultaneously to **preserve, abolish, and elevate**.

Which is almost exactly what we're doing:

- Preserve Hegel's observable semantics.
- Abolish dependence on its reference implementation.
- Elevate its behavior into an independently executable specification.

[Read the property guide](https://yrashk.com/aufheben/properties.html) for explanations and highlighted source for each differential family. [Compare the original bindings](https://yrashk.com/aufheben/baselines.html) or [build the site locally](docs/README.md).

[Conformance findings](https://yrashk.com/aufheben/findings.html) collect reproducible differences between the original bindings, the Rust-backed oracle and native ports.

## Try a failing property

Can a meter receive more than ten units in a packet? It accepts up to
five readings, each between zero and five. Let's test the claim that
the total always stays at or below ten.

From the repository root, run this with Python 3.11 or later.
The example uses the local Python engine and the standard library.

```sh
cd implementations/python
python3 -S - <<'PY'
import hegel
from hegel import generators as g

def check_meter(tc):
    count = tc.draw(g.integers(0, 5))
    readings = [tc.draw(g.integers(0, 5)) for _ in range(count)]
    assert sum(readings) <= 10, readings

try:
    hegel.run(check_meter, seed=42, test_cases=16, database=None,
              phases=[hegel.Phase.generate])
except AssertionError as failure:
    print("Alarm", failure)
PY
```

You should see **`Alarm [5, 5, 2, 0]`**. The eighth packet totals twelve.
Running only the generation phase keeps that first counterexample.

Now change `<= 10` to `!= 10` to trip the alarm only at ten. The same
packet passes. Three packets later you get **`Alarm [4, 1, 1, 3, 1]`**.
[Follow the choices](https://yrashk.com/aufheben/properties.html#total-schedule)
or [pick another language](https://yrashk.com/aufheben/#implementations)
for a first property, setup instructions and expected output.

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

Every engine runs in its own language. **Native adaptation** means the
port retains or adapts code from the original frontend. **From scratch**
means a new frontend, which can still follow an existing API, reuse tests
or implement published algorithms. Both kinds run without Hegel’s Rust core.

**Upstream comparisons** exercise the unmodified bindings with their own
Rust dependencies in a separate test environment. Their results belong to
those bindings. The native property tables measure Aufheben's workers.

Each manual takes you from a first property to testing a function and repeating a failure.
[Compare all implementations](https://yrashk.com/aufheben/#implementations)
or [browse their source](implementations/). The [catalog](docs/ports.json)
distinguishes both Ruby and both Swift APIs. Each directory contains a
`NATIVE.md` detailing source revisions, retained files and engine changes.
See the [port inventory](implementations/PORTS.md) for licenses and toolchains.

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
directory. The [Blood](implementations/blood/MAINTENANCE.md),
[Clever](implementations/clever/MAINTENANCE.md),
[Common Lisp (SBCL)](implementations/sbcl/MAINTENANCE.md),
[V](implementations/v/MAINTENANCE.md) and [Zig](implementations/zig/MAINTENANCE.md) maintenance notes include commands for their
supported subsets and report skipped cases. The [coverage matrix](CONFORMANCE.md) records which behaviors have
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
contains the oracle, generators and reports for the default families and
additional opt-in campaigns. The [original binding baselines](baselines/README.md)
run unmodified upstream projects with their Rust dependencies separately
to distinguish frontend behavior from native engine differences.
