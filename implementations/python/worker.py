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
            if p["kind"] not in ("tree", "tuple", "ipv4", "ipv6", "uuid", "binary", "text", "characters", "float", "float-prefix", "integer", "affine", "list", "streams", "counted", "counted-sum", "dependent"):
                raise ValueError("unsupported replay program")
            event = replay(p, case["blob"], fail_always=(p["kind"] in ("tuple", "float") and "fail_at" not in p) or p["kind"] in ("tree", "ipv4", "ipv6", "uuid", "binary", "text", "characters"))
            passing_replay = p["kind"] in ("float", "float-prefix", "tuple", "list", "integer", "affine", "counted", "counted-sum", "streams", "dependent") and "fail_at" in p and event["verdict"] == "pass"
            observed = case.get("observe_rejection") is True and event["verdict"] == "reject"
            if event["verdict"] != "fail" and not (passing_replay or observed):
                raise ValueError("failure did not reproduce")
            response = encode(dict(event=event, blob=blob(node_values(event["choice_nodes"]))))
        elif op == "run":
            trace, result = run_program(**case)
            response = encode(dict(trace=trace, result=result))
        else:
            raise ValueError("unknown operation")
    except Exception as exc:
        response = dict(error=str(exc))
    print(json.dumps(response, allow_nan=False), flush=True)
