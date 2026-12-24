#!/bin/sh
# Suppression, early cutoff and an aborted batch of copying attempts.
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -r "$dir"' EXIT
for mode in early late abort; do
    case "$mode" in
        early) edit='s/valid < 10/valid < 9/' ;;
        late) edit='s/valid < 10/valid <= 10/' ;;
        abort) edit='/result.rejected++;/a\            if (tc.proposal) attempts = 0;' ;;
    esac
    sed "$edit" ../implementations/c/hegel.c >"$dir/hegel.c"
    "${CC:-cc}" -I../implementations/c ${CPPFLAGS:-} -O1 -std=c11 -ffp-contract=off -DAH_EXTENDED \
        ../implementations/c/worker.c "$dir/hegel.c" ${JSON_LIB:--ljson-c} -lm -lz -o "$dir/worker"
    python list_late_health.py --worker c "$dir/worker" --out "$dir/result.json"
    report=reports/list-late-health-control-$mode.json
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
    raise SystemExit('Changed health boundary mutation')
PY
    fi
done
