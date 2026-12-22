"""JSON lines adapter. Run with python -S worker.py."""
import json
import sys
from hegel.engine import replay, run_program
from hegel.wire import blob, decode, encode, node_values

for line in sys.stdin:
    try:
        case = decode(json.loads(line))
        op = case.pop("op", "run")
        if op == "replay":
            p = case["program"]
            if p["kind"] != "tuple":
                raise ValueError("expected tuple")
            event = replay(dict(p, fail_at=()), case["blob"])
            response = encode(dict(event=event, blob=blob(node_values(event["choice_nodes"]))))
        elif op == "run":
            trace, result = run_program(**case)
            response = encode(dict(trace=trace, result=result))
        else:
            raise ValueError("unknown operation")
    except Exception as exc:
        response = dict(error=str(exc))
    print(json.dumps(response, allow_nan=False), flush=True)
