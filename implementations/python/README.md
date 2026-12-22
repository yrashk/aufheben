# Native Python port

Work in progress. The engine matches 669 frozen runs including 196 failure replays.
The 35-family [fresh campaign](../../properties/reports/python-first.json) matched all 875 inputs.
The public frontend is still pending. The engine uses the standard library. Its algorithms are
adapted from Aufheben's Racket implementation and the MIT-licensed Hegel
reference (see LICENSE.hegel). It does not load the reference package.

From this directory run `python -S -m unittest -q`. To compare the new
alphabet and probability programs, run from the oracle environment in
`properties/` with `python differential.py --replay-all reports/edges.json
--worker python -S ../implementations/python/worker.py`.
