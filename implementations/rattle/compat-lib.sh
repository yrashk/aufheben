#!/bin/sh
# Only for rustc cross-checks. Erase the proof-only fields and clauses in
# lib.rt. Keep executable constructors, branches and arithmetic unchanged.
set -eu
cp src/stream.rs src/tests.rs "$1/"
sed -e '/^#\[total\]$/d' -e '/^    #\[total\]$/d' \
    -e '/^ *requires {/d' -e '/^ *ensures {/d' \
    -e '/^use std::marker::Model;$/d' -e '/^#\[derive(Drop)\]$/d' \
    -e '/^    ghost /d' -e '/^impl Model for /,/^}/d' \
    src/lib.rt > "$1/lib.rs"
