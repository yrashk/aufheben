"""Exercise the actual public API using the shared property callbacks.

Start with python -S. The frontend and its engine must come from this
directory. Only the recorder, never the reference wheel, is shared.
"""
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent
sys.path.append(str(ROOT.parents[1] / "properties"))
import oracle
from hegel.wire import decode, encode

if Path(oracle.h.__file__).resolve().parent != ROOT / "hegel":
    raise RuntimeError("expected the local frontend")

for line in sys.stdin:
    try:
        case = decode(json.loads(line))
        run = oracle.record(case["program"], case["seed"], case["budget"])
        response = encode(dict(trace=run["trace"], result=run["result"]))
    except Exception as exc:
        response = dict(error=str(exc))
    print(json.dumps(response, allow_nan=False), flush=True)
