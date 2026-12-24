#!/bin/sh
# Build isolated Pascal variants so no stale unit can mask the mutation.
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -r "$dir"' EXIT
cp ../implementations/pascal/*.pas "$dir/"
for mode in disabled uncached; do
    case "$mode" in
        disabled) edit='s/then Remaining := 5;/then Remaining := 0;/' ;;
        uncached) edit='s/if Known then Continue;/if False then Continue;/' ;;
    esac
    sed "$edit" ../implementations/pascal/hegel.pas >"$dir/hegel.pas"
    (cd "$dir" && "${FPC:-fpc}" -B -Fu. -O2 -Sa worker.pas)
    python list_copy_budget.py --seed 0 --worker pascal "$dir/worker" --out "$dir/result.json"
    report=reports/list-copy-budget-control-$mode.json
    if [ "${1:-}" = --record ]; then
        cp "$dir/result.json" "$report"
    else
        python - "$dir/result.json" "$report" <<'PY'
import json, sys
from pathlib import Path
actual, expected = (json.loads(Path(path).read_text()) for path in sys.argv[1:])
for batch in (actual, expected):
    del batch['revision']
if actual != expected:
    raise SystemExit('Changed copy mutation')
PY
    fi
done
