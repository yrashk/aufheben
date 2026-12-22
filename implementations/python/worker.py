"""JSON lines adapter. Run with python -S worker.py."""
import json
import sys
from hegel.engine import run_program
from hegel.wire import decode, encode

for line in sys.stdin:
    try:
        trace, result = run_program(**decode(json.loads(line)))
        response = encode(dict(trace=trace, result=result))
    except Exception as exc:
        response = dict(error=str(exc))
    print(json.dumps(response, allow_nan=False), flush=True)
