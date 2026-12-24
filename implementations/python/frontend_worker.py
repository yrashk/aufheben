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
from hegel.engine import matches, tuple_thresholds, verdict
from hegel.wire import blob, choices, decode, encode, node_values

if Path(oracle.h.__file__).resolve().parent != ROOT / "hegel":
    raise RuntimeError("expected the local frontend")


def product(spec):
    def part(item):
        if item["kind"] == "tuple":
            return product(item)
        if item["kind"] in oracle.VALUE_KINDS:
            return oracle.generator(item)
        return oracle.ref.compile_generator(item)
    return oracle.g.tuples(*(part(item) for item in spec["parts"]))


def replay_failure(p, encoded, observe_rejection=False):
    multi = p["kind"] in ("float-prefix", "streams", "counted", "counted-sum", "dependent")
    if p["kind"] == "list":
        gen = oracle.g.lists(oracle.g.integers(p["lo"], p["hi"]),
                             min_size=p["minimum"], max_size=p["maximum"])
    elif p["kind"] in ("tree", "ipv4", "ipv6", "uuid", "binary", "text", "characters", "float"):
        gen = oracle.generator(p)
    elif p["kind"] == "tuple":
        gen = product(p)
    elif p["kind"] in ("integer", "affine"):
        gen = oracle.ref.compile_generator(p)
    elif not multi:
        raise ValueError("unsupported replay program")

    completed = None

    def prop(tc):
        nonlocal completed
        if multi:
            draws = []
            total = oracle.ref.draw(tc, p, draws)
            if p["kind"] == "float-prefix":
                status = verdict(p, draws)
                draws = oracle.portable(draws)
                if status == "fail":
                    raise oracle.ref.Counterexample(draws, tc._handle.nodes)
                completed = dict(phase="final", verdict=status, draws=draws,
                                 choice_nodes=tc._handle.nodes.copy())
                return
            if (p.get("even_only") and total % 2) or total % p.get("multiple_of", 1):
                if observe_rejection:
                    completed = dict(phase="final", verdict="reject", draws=draws,
                                   choice_nodes=tc._handle.nodes.copy())
                    tc.assume(False)
                return
            if "fail_at" in p and p["fail_at"] <= total <= p.get("fail_through", total):
                raise oracle.ref.Counterexample(draws, tc._handle.nodes)
            if "fail_at" in p:
                completed = dict(phase="final", verdict="pass", draws=draws, choice_nodes=tc._handle.nodes.copy())
            return
        value = tc.draw(gen)
        if p["kind"] in ("tuple", "float") and "fail_at" in p:
            if verdict(p, [value]) == "pass":
                completed = dict(phase="final", verdict="pass", draws=[oracle.portable(value)],
                               choice_nodes=tc._handle.nodes.copy())
                return
        elif p["kind"] not in ("tuple", "tree", "ipv4", "ipv6", "uuid", "binary", "text", "characters", "float"):
            total = sum(value) if p["kind"] == "list" else value
            if (p.get("even_only") and total % 2) or total % p.get("multiple_of", 1):
                if observe_rejection:
                    completed = dict(phase="final", verdict="reject", draws=[oracle.portable(value)],
                                   choice_nodes=tc._handle.nodes.copy())
                    tc.assume(False)
                return
            if "fail_at" not in p or not p["fail_at"] <= total <= p.get("fail_through", total):
                if p["kind"] in ("list", "integer", "affine") and "fail_at" in p:
                    completed = dict(phase="final", verdict="pass", draws=[oracle.portable(value)],
                                   choice_nodes=tc._handle.nodes.copy())
                return
        raise oracle.ref.Counterexample(value, tc._handle.nodes)

    try:
        oracle.h.run(prop, database=None, reproduce_blob=encoded)
    except oracle.h.DidNotReproduce:
        # The public runner also raises this on a malformed tape. Only
        # expose a completed callback with a matching consumed prefix.
        if completed is None:
            raise
        consumed = node_values(completed["choice_nodes"])
        forced = {i for i, node in enumerate(completed["choice_nodes"]) if node["was_forced"]}
        if not matches(choices(encoded), consumed, forced):
            raise
        return dict(event=completed, blob=blob(consumed))
    except oracle.ref.Counterexample as failure:
        value, nodes = failure.args
        draws = value if multi else [oracle.portable(value)]
        event = dict(phase="final", verdict="fail", draws=draws, choice_nodes=nodes)
        return dict(event=event, blob=blob(node_values(nodes)))
    raise ValueError("expected failure")


def generate(p, seed, budget):
    if p["kind"] == "counted-sum" and p.get("shrink") is not False and not (
            p.get("shrink") is True and (p.get("fail_at") == 0 or (p.get("fail_at") == 1 and p["hi"] <= 10))):
        raise ValueError("counted-sum requires shrink=false or shrink=true with an empty or unit minimum")
    def has_value(spec):
        return spec["kind"] in oracle.VALUE_KINDS or (
            spec["kind"] == "tuple" and any(map(has_value, spec["parts"])))
    if p["kind"] == "tuple" and has_value(p):
        run = oracle.ref.record(tuple_thresholds(p), seed, budget=budget, generator=product(p))
        for event in run["trace"]:
            event["draws"] = oracle.portable(event["draws"])
    else:
        run = oracle.record(p, seed, budget)
    if p["kind"] == "counted-sum" and p["shrink"] and p["fail_at"] == 1:
        for e in run["trace"]:
            if e["phase"] == "generate" and e["verdict"] == "fail" and (
                    e["draws"][1] < 1 or p.get("multiple_of", 1) != 1 or p.get("even_only")):
                raise ValueError("unsupported sum prefix")
    return dict(trace=run["trace"], result=run["result"])


for line in sys.stdin:
    try:
        case = decode(json.loads(line))
        op = case.get("op", "run")
        if op == "replay":
            response = encode(replay_failure(case["program"], case["blob"], case.get("observe_rejection") is True))
        elif op == "run":
            response = encode(generate(case["program"], case["seed"], case["budget"]))
        else:
            raise ValueError("unknown operation")
    except Exception as exc:
        response = dict(error=str(exc))
    print(json.dumps(response, allow_nan=False), flush=True)
