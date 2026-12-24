#!/bin/sh
set -eu
cd "$(dirname "$0")/../implementations/ada"
dir=$(mktemp -d build/cancel.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
for name in raw recorded accepted; do
    case "$name" in
        raw) change='s/Y : constant Big_Integer := Project (Raw)/Y : constant Big_Integer := Convert.To_Big_Integer (Raw)/' ;;
        recorded) change='s/Save_Integer (Final)/Save_Integer (Raw)/' ;;
        accepted) change='s/"shrink", Accepted/"shrink", False/' ;;
    esac
    mkdir "$dir/$name"
    sed -e "$change" -e "s/procedure Worker is/procedure Mutant is/;s/end Worker;/end Mutant;/" worker.adb >"$dir/$name/mutant.adb"
    (cd "$dir/$name" && gnatmake -q -gnat2022 -gnata -O2 -I../../.. -aO../.. mutant.adb -o worker -bargs -static)
done
(
    cd ../../properties
    path="../implementations/ada/$dir"
    python cancel_filter.py --worker raw "$path/raw/worker" --worker recorded "$path/recorded/worker" \
        --worker accepted "$path/accepted/worker" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/cancel-filter-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('cancel-filter mutation drift')
PY
    fi
)
