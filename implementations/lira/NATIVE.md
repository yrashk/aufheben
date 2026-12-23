# Lira implementation notes

**From scratch.** [hegel.fi](hegel.fi) contains the seed expansion,
xoshiro256++ step, child streams, parameter consumption and property loop.
[Fiat 399b140](https://github.com/yrashk/fiatasm/tree/399b140d5d638033cb9d6afc78ec586d60a855d4)
assembles the Lira source using its x86-64 and ELF object rules. Build
Fiat with `make` at the root of its checkout.

[worker.c](worker.c) provides the SysV entry point, floating-point devices
and JSON transport. The devices share proposal state within a single
thread. They never read the random state. No Rust core or other port is
linked. Other Fiat targets have not been tested.

For tuple runs, the JSON device supplies the tree in preorder and storage
for previous tapes. [worker.fi](worker.fi) groups identical subtrees by
arity, selects donors, tests the first probability, and copies a range of
bits. It compares proposals with previous tapes before restoring forced
values. The scheduler uses a 64-bit word per tape, hence the 64-field
limit. The scalar example still runs without JSON support.
