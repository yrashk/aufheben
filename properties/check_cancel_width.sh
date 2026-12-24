#!/bin/sh
# Compare a wrapping decimal remainder with the checked implementation.
set -eu
cd "$(dirname "$0")/../implementations/c"
dir=$(mktemp -d "$PWD"/build/remainder.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed 's/divisor <= (uwide)-1\/10/divisor > 0/' projection.inc >"$dir/projection.inc"
cp worker.c "$dir/"
${CC:-cc} -I. ${CPPFLAGS:-} -O2 -std=c11 -ffp-contract=off "$dir/worker.c" hegel.c \
    ${JSON_LIB:--ljson-c} -lm -lz -o "$dir/worker"
cd ../../properties
CANCEL_WRAP="$dir/worker" python -m unittest test_cancel_filter.Cancellation.test_scalar_boundary
