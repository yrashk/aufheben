# Original binding baselines

These external consumers run the original frontends with their own Rust
dependencies. No native Aufheben implementation participates. The reports
compare against the frozen 0.53.8 corpus. See [source links and remaining
projects](../implementations/PORTS.md).

| Original | Core | Exact seeded runs / compared | Blob matches / tried | Report |
| --- | --- | --- | --- | --- |
| Python 0.6.1 | 0.53.8 | 739 / 739 | 198 / 198 | [full](reports/python.json) |
| Rust 0.54.8 | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/rust.json) |
| Go | 0.53.8 | 388 / 586 | 198 / 198 | [callbacks](reports/go.json) |
| C++ | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/cpp.json) |
| C# | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/csharp.json) |
| F# | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/fsharp.json) |
| Java JNA | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/java.json) |
| TypeScript | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/typescript.json) |
| meganemura Ruby 0.5.11 | 0.53.8 | 586 / 586 | 198 / 198 | [callbacks](reports/meganemura.json) |
| hiasinho Ruby 0.1.0 | 0.44.0 | 188 / 495 | 190 / 190 | [cross-version callbacks](reports/hiasinho.json) |

Python uses an isolated interpreter and checks the installed wheel and PyO3
extension. It shares the fixture producer, so it detects drift but cannot
independently validate the recorder. It compares the complete stored trace
and result including choice nodes, phases and failure blobs. Explicit Python
blob replay exposes one unreported failure without choice nodes or a new blob.

Run `python -I observation.py` for an [independent precision probe](reports/python-observation.json).
It exits nonzero for three rounded arguments. At 2⁶³ + 1 the callback and
choice node retain 9223372036854775809, while Python's
[`_to_jsonable`](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/_observability.py#L56)
converts the argument to a float equal to 2⁶³. The main recorder reads the
callback directly, so perfect fixture matches cannot reveal this loss.

The .NET adapter selects C# `Property.Test` and `Generators` or F# `Hegel.test`
and `Gen` explicitly. Both builds use the same upstream C# engine bridge.

Other workers compare chronological callback draws, verdicts and final status.
They exercise integers, dependent bounds, lists, affine maps and plain and
weighted booleans where supported. Rust, C++ and Go use unsigned generators for the five wide intervals. Hiasinho accepts signed 64-bit bounds.
Hiasinho lacks the boolean, map and suppression APIs used here. Skips include
adapter gaps and never count as matches. Blob replay checks the failing draws
and verdict. It does not check whether these bindings emit identical blobs.

Go's [runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/go/runner.go#L864)
calls the property again for failure reporting. All 198 differing runs match
through the entire oracle trace, then repeat the last failure exactly once.
Only this precise pattern is classified as a frontend difference. The
[older Ruby runner](https://github.com/hiasinho/hegel-ruby/blob/35927a2f4bde5af2de485ad9b4495ba6da108e6d/lib/hegel/runner.rb)
also replays failures, but 307 comparisons diverge earlier or otherwise differ.
Treat these as unresolved across versions. A mismatch alone cannot identify a
frontend bug. Check the adapter and compare with a same-version core first.

## Reproduce on Linux x86-64

Run inside this directory. Python 3.12 in a fresh virtual environment works.
The other adapters use Rust 1.100.1 with Cargo, g++ 14 (reflection and throw-site capture disabled), Go 1.26.12, .NET SDK 9 with .NET 8 reference packs and runtime, Java 21, Node 24 with npm, Ruby 3.4 with ffi, and curl.
Select any subset of the names for preparation. The default cache is
`~/.cache/aufheben/baselines`. Use the same `--cache PATH` for both commands
if overriding it. Preparation verifies SHA-256 pins, extracts into scratch
space, and builds consumers separately from the upstream checkout.

```sh
python -m pip install hegeltest==0.6.1
python -m unittest test_baseline
python run.py python
gem install ffi -v 1.17.4
CGO_ENABLED=0 python prepare.py rust cpp csharp fsharp go java typescript meganemura hiasinho
for name in rust cpp csharp fsharp go java typescript meganemura hiasinho; do
  python run.py "$name"
done
```

Each run replaces its JSON report. Use `--out PATH` for a separate result.
Reports group the first differing field by program family and preserve a
representative request with its fixture path and index. Exit status is nonzero
for unexpected differences (currently hiasinho), preparation errors and
worker crashes. Add `--strict` to fail on the extra reporting callbacks too.
Remaining original projects are untested until a report is linked here.
