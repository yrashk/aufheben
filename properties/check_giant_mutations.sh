#!/bin/sh
# Mutate random byte selection and signed recording independently.
set -eu
cd "$(dirname "$0")/../implementations/c"
mkdir -p build
dir=$(mktemp -d build/giant.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed 's/word(s) >> 32/word(s) >> 40/' big.inc > "$dir/big.inc"
cp hegel.c "$dir/byte.c"
# Resolve the unmodified big.inc first for the recording mutation.
sed 's/n > pos + 5/n > pos + 4 + AH_BITS\/8/;s@#include "big.inc"@#include <big.inc>@' hegel.c > "$dir/padding.c"
for name in byte padding; do
    "${CC:-cc}" -I. ${CPPFLAGS:-} -DAH_EXTENDED -std=c11 -ffp-contract=off -O2 \
        worker.c "$dir/$name.c" ${JSON_LIB:--ljson-c} -lm -lz -o "$dir/$name"
done
(
    cd ../../properties
    path="../implementations/c/$dir"
    python giant_translation.py --worker byte "$path/byte" --worker padding "$path/padding" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
import sys
from pathlib import Path

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/giant-translation-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed translated integer controls')
PY
    fi
)
