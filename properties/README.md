# Port conformance

A worker reads one UTF-8 JSON object per line and flushes one JSON response
per request. It must reset engine state between requests. Keep stdout for
the protocol. Each request contains only `program`, `seed` and `budget`.
The response contains `trace` and `result`. See
[the Racket adapter](../implementations/racket/worker.rkt) and the
[fixture format](../implementations/racket/README.md). Preserve JSON types
and integer precision. The harness checks draws, individual choice nodes,
partial draws, verdicts, phases, shrink acceptance, final results and blobs.

For floating-point bounds preserve the sign in input numbers such as
`-0.0`. In observations the negative zero choice and any negative zero
bound use `["float",["integer","9223372036854775808"]]`. The callback
uses `["f64","8000000000000000"]`. Positive zero stays numeric `0.0` in
the observation and has sixteen zero digits in the callback. Compare
the bits even when numeric equality would identify both zeros.

Run from this directory. Substitute the port command after `--worker`.
The offline runner uses the Python standard library and the frozen corpus.
Each port should also provide a native standalone check, including actual
replay of every failure blob and properties running on its own engine.

```sh
python3 -S conformance.py --worker racket ../implementations/racket/worker.rkt
```

Use a separate environment to produce oracle data and run fresh comparisons.

```sh
python3 -m venv /tmp/aufheben-reference
. /tmp/aufheben-reference/bin/activate
python -m pip install -r requirements.txt
python -m unittest -q
python reference.py --check
python reference.py --extra ../fixtures/extra.json --check
python composition.py --check
python oracle.py --check
python budgets.py --check
python outcomes.py --check
python dependent_edges.py --check
python unsigned64.py --check
python differential.py --vary-budget --cases 50 --out /tmp/campaign.json --worker racket ../implementations/racket/worker.rkt
```

Run the [differential procedures](DIFFERENTIAL.md) for minimized witnesses
and negative controls. Never include a reference library in the port.
