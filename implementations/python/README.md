# Native Python port

Work in progress. The generation-only milestone covers 453 frozen runs.
Failure shrinking, floating-point generation and the public frontend are
still pending. The engine uses the standard library. Its algorithms are
adapted from Aufheben's Racket implementation and the MIT-licensed Hegel
reference (see LICENSE.hegel). It does not load the reference package.

From this directory run `python -S -m unittest -q`. To compare the new
alphabet and probability programs, run from the oracle environment in
`properties/` with `python differential.py --replay-all reports/edges.json
--worker python -S ../implementations/python/worker.py`.
