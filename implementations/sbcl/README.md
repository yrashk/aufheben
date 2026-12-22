# Scalar properties in Common Lisp

Tested with SBCL 2.5.2 on Debian 13 x86-64 and system libz.so.1.
No Quicklisp packages or Hegel native libraries are required.
Load the public API from this directory.

```lisp
(load "hegel.lisp")
(in-package #:aufheben)

(let ((numbers (integers -30 30)))
  (flet ((property ()
           (let ((n (draw numbers)))
             (assume (evenp n))
             (when (>= n 7) (fail)))))
    (let ((result (check #'property :seed 7 :test-cases 128)))
      (when (typep result 'failure)
        (print (failure-values result)) ; (8)
        (replay #'property (failure-blob result))))))
```

Generators are nullary functions. Use `booleans` with an optional
probability or `map-generator` with a unary function and a generator.
`check` returns a failure object, `:pass`, `:health-check` or
`:unsatisfiable`. The `:observe` function receives a property list per
callback. Nested checks bind their own trial state. A replay signals an
error if the changed property no longer fails.

## Verification

```sh
./test.sh
echo '{"seed":7,"budget":1,"program":{"kind":"integer","lo":0,"hi":9}}' | ./worker.sh
```

The native tests exercise 100 generated intervals with nested deterministic
checks, big integer tapes, mutation, reduction, failure replay, a changed
predicate, malformed input and rejection cutoffs. The standalone verifier
matched 466 complete runs, 15,644 callbacks and 134 replays. It skipped
273 unsupported runs.

From the properties directory, use the pinned oracle environment to repeat
the fresh campaign and historical checks.

```sh
w=../implementations/sbcl/worker.sh
python differential.py --family integer --family dependent --family weighted \
  --family mapped --family dependent-pool --family bigint --family product \
  --family signed-endpoints --cases 48 --vary-budget --seed 84256101 \
  --out /tmp/sbcl-fresh.json --worker "$w"
python recheck.py /tmp/sbcl-fresh.json reports/elixir-scalars.json \
  --replay --check-fixed --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python matrix.py --out /tmp/sbcl-matrix.json --worker sbcl "$w"
```

384 fresh and 1,344 historical programs matched, with 302 independent
replays and 302 changed-predicate controls. The mixed tape campaign passed
21 raw and 43 compressed cases including prefix and decoder checks.

## Limits

The worker handles scalar integers, dependent integer intervals, booleans,
weighted booleans, affine transformations, constants, sampling and simple
tuples. Only single integer choices support failure reduction. General
nested mutation, multiple failures, arbitrary exceptions, collection and
text generation, floats, state machines, database and target search remain
open. The encoder follows short single-block compression through 128 raw
bytes. Longer payloads or exceptional code lengths fall back to system
zlib and may differ in compressed bytes. The binary logarithm primitive
and system library loading are SBCL-specific.
