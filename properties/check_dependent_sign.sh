#!/bin/sh
# Lose the negative carry or drop the sign byte in the canonical recording.
set -eu
cd "$(dirname "$0")/../implementations/c"
dir=$(mktemp -d build/sign.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed 's/i || neg; i--/i; i--/' hegel.c >"$dir/carry.c"
sed 's/bool extend = !size || .*;/bool extend = !size;/' hegel.c >"$dir/extend.c"
for kind in carry extend; do
    "${CC:-cc}" -I. ${CPPFLAGS:-} -std=c11 -O1 -ffp-contract=off -DAH_EXTENDED \
        worker.c "$dir/$kind.c" ${JSON_LIB:--ljson-c} -lm -lz -o "$dir/$kind"
done
(
cd ../../properties
path="../implementations/c/$dir"
python dependent_sign.py --worker carry "$path/carry" --worker extend "$path/extend" --out "$path/observed.json"
if [ "$#" = 1 ]; then
    cp "$path/observed.json" "$1"
else
    python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys
actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/dependent-sign-control.json').read_text())
for data in actual,expected:
    del data['revision']
if actual != expected:
    raise SystemExit('Changed signed interval controls')
PY
fi
)
