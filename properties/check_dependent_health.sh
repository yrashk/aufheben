#!/bin/sh
# Compile faults in isolated directories so the working binaries stay intact.
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d "$PWD/../implementations/ada/build/health.XXXXXXXX")
trap 'rm -r "$dir"' EXIT
ada="$PWD/../implementations/ada"
pascal="$PWD/../implementations/pascal"
cp "$ada/worker.adb" "$dir/worker.adb"
sed 's/Invalid >= 50/Invalid > 50/' "$ada/hegel-dependents.adb" >"$dir/hegel-dependents.adb"
sed 's/(Valid >= 10) and not LastRejected/(Valid >= 10)/' "$pascal/worker.pas" >"$dir/donor.pas"
sed 's/Invalid > 458/Invalid >= 458/g' "$pascal/worker.pas" >"$dir/limit.pas"
(
    cd "$dir"
    gnatmake -q -gnat2022 -gnata -O2 -I"$ada" worker.adb -o late -bargs -static
    for name in donor limit; do
        "${FPC:-fpc}" -Fu"$pascal" -FU. -O2 -Sa "$name.pas"
    done
)
python dependent_health.py --worker late "$dir/late" --worker donor "$dir/donor" --out "$dir/control.json"
python dependent_health.py --seed 0 --worker late "$dir/late" --worker limit "$dir/limit" --out "$dir/control-edge.json"
for name in control control-edge; do
    report="reports/dependent-health-$name.json"
    if [ "${1-}" = --record ]; then
        cp "$dir/$name.json" "$report"
    else
        python - "$dir/$name.json" "$report" <<'PY'
import json
from pathlib import Path
import sys

actual, expected = (json.loads(Path(name).read_text()) for name in sys.argv[1:])
for data in actual, expected:
    del data['revision']
if actual != expected:
    raise SystemExit('Changed dependent filter controls')
PY
    fi
done
