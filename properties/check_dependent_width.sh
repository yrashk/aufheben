#!/bin/sh
# Run the same Lua property with a broken reader or a noncanonical writer.
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -r "$dir"' EXIT
for name in signed extension; do
    mkdir "$dir/$name"
    cp ../implementations/lua/*.lua "$dir/$name/"
done
sed -i 's/local unsigned = code >= 5 and code <= 9/local unsigned = false/' "$dir/signed/recording.lua"
sed -i '/local bytes = projection.signed_bytes(x)/a\            bytes = bytes .. string.char(bytes:byte(-1) >= 128 and 255 or 0)' "$dir/extension/recording.lua"
python dependent_width.py --worker signed "${LUA:-lua} $dir/signed/worker.lua" \
    --worker extension "${LUA:-lua} $dir/extension/worker.lua" --out "$dir/observed.json"
# Keep the module and line in error witnesses, excluding the random directory.
sed -i "s|$dir/||g" "$dir/observed.json"
if [ "$#" = 1 ]; then
    cp "$dir/observed.json" "$1"
else
    python - "$dir/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/dependent-width-control.json').read_text())
for data in actual, expected:
    del data['revision']
from lua_diagnostics import stable_diagnostics
if stable_diagnostics(actual) != stable_diagnostics(expected):
    raise SystemExit('Changed mixed-width replay controls')
PY
fi

# Reintroduce half-unit bias and require the old signatures, including
# the one fresh unfiltered draw on which the old algorithm survived.
mkdir "$dir/round"
cp ../implementations/lua/*.lua "$dir/round/"
sed -i '/local whole, fraction = math.modf(x)/,/return math.max(lo, math.min(hi, whole))/c\    return math.max(lo, math.min(hi, x < 0 and math.ceil(x-0.5) or math.floor(x+0.5)))' "$dir/round/stream.lua"
for batch in 0:-edge 1518101: 1518257:-fresh; do
    python dependent_round.py --seed "${batch%:*}" --worker lua "${LUA:-lua} $dir/round/worker.lua" --out "$dir/round.json"
    python - "$dir/round.json" "reports/dependent-round-before${batch#*:}.json" <<'PY'
import json
from pathlib import Path
import sys
observed, before = (json.loads(Path(p).read_text()) for p in sys.argv[1:])
if observed['sha256'] != before['sha256'] or observed['workers']['lua'] != before['workers']['lua']:
    raise SystemExit('Changed inverse CDF rounding control')
PY
done
