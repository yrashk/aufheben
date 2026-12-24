#!/bin/sh
# Both faults can affect the search without affecting blob decoding.
set -eu
cd "$(dirname "$0")/../implementations/cobol"
mkdir -p build
dir=$(mktemp -d build/mask.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
for kind in unmasked collision; do
    case "$kind" in
        unmasked) expr='s/move 0 to sh-kind perform sh-search/continue/' ;;
        collision) expr='s/or sh-key(sh-slot) = ah-value/or 1 = 1/' ;;
    esac
    sed "$expr" scalar.cpy > "$dir/$kind.cpy"
    sed "s@copy \"scalar.cpy\".@copy \"$dir/$kind.cpy\".@" worker.cob > "$dir/$kind.cob"
    "${COBC:-cobc}" -free -x -o "$dir/$kind" "$dir/$kind.cob" -lz
done
(
cd ../../properties
path="../implementations/cobol/$dir"
python masked_distance.py --seed 0 --worker unmasked "$path/unmasked" \
    --worker collision "$path/collision" --out "$path/observed.json"
python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/masked-byte-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Masked search mutation evidence changed')
PY
)
