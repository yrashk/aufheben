# Portable oracle traces

These programs are recorded through the Python frontend and bundled Rust core.
The standalone Racket, Python and Nim verifiers include this directory. From
properties/ run `python oracle.py --check` for values and floats, and
`python budgets.py --check` and `python outcomes.py --check` for the corresponding
files. See [the campaigns](../../properties/DIFFERENTIAL.md) for the two
reduced integer and Unicode index regressions. Run `python dependent_edges.py --check` for the dependent integer boundaries.

The oracle-values-1 envelope follows the v2 run format with typed top-level
draws. Float draws use ["f64", hex] with 16 big-endian hex digits, including
binary32 values as promoted by Python. This preserves signed zero and NaN
payloads. Binary draws use ["bytes", base64]. Sets use ["set", sorted_values].
Tuples are arrays. Dictionaries here have string keys. Primitive nodes retain
the reference wire format with large integer tagging. An interrupted call
records the partial tape when a generator rejects before completing its draw.

Lengths and bounds are inclusive. The unique program draws a list without
duplicates. The dictionary selects keys from values and draws boolean values.
The flatmap program draws n in [lo, hi] then n booleans and returns [n, flags].
Filter accepts integers not divisible by divisor. Permutation and subsequence
operate on the supplied values in order. Text draws Unicode code points from
the given alphabet. The pinned generator constructors in properties/oracle.py
define the remaining defaults.

IPv4 addresses use dotted decimal. The ipv6 program with mixed=true
draws either version. IPv6 uses 32 lowercase hex digits of network-order
bytes. The selected address version is retained even for IPv4-mapped
IPv6. Host offsets and their maxima use the usual lossless integer tags.
