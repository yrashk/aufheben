"""Record real Python test invocations, including unreported confirmation runs."""
import argparse
import json
import os
import random
import struct
from pathlib import Path

os.environ["HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES"] = "1"

import hegel as h
from hegel import generators as g

FILE = Path(__file__).resolve().parents[1] / "fixtures" / "fixtures.json"
SEEDS = (0, 1, 42, 65537, 2**63, 2**64 - 1)
_rng = random.Random(1234)
EXTRA_SEEDS = (*range(2, 21), 2026, *(_rng.getrandbits(64) for _ in range(32)))
PROGRAMS = [
    dict(kind="boolean"),
    dict(kind="integer", lo=7, hi=7),
    dict(kind="integer", lo=-100, hi=-1),
    dict(kind="integer", lo=-(2**63), hi=2**63 - 1),
    dict(kind="integer", lo=-100, hi=100, fail_at=10),
    dict(kind="integer", lo=-100, hi=100, even_only=True, fail_at=10),
    dict(kind="dependent", lo=-20, hi=20),
    dict(kind="list", lo=-3, hi=3, minimum=2, maximum=5),
    dict(kind="list", lo=0, hi=9, minimum=0, maximum=6, fail_at=7),
]
OPTIONS = dict(test_cases=32, database=None, derandomize=False,
               stop_on_first_failure=True, report_multiple_failures=False,
               unbounded_choices=False, observability=False)
PHASES = (h.Phase.generate, h.Phase.shrink)


class Counterexample(Exception):
    pass


def compile_generator(p):
    kind = p["kind"]
    if kind == "weighted":
        return g.weighted_booleans(p["p"])
    if kind == "integer":
        return g.integers(p["lo"], p["hi"])
    if kind == "boolean":
        return g.booleans()
    if kind == "constant":
        return g.just(p["value"])
    if kind == "sample":
        return g.sampled_from(p["values"])
    if kind == "affine":
        return g.integers(p["lo"], p["hi"]).map(lambda x: p["scale"] * x + p["offset"])
    if kind == "sequence":
        return g.lists(compile_generator(p["element"]), min_size=p["minimum"], max_size=p["maximum"])
    if kind in ("tuple", "branch"):
        constructor = g.tuples if kind == "tuple" else g.one_of
        return constructor(*(compile_generator(part) for part in p["parts"]))
    raise ValueError(p)


def draw(tc, p, draws):
    def take(gen):
        value = tc.draw(gen)
        draws.append(value)
        return value

    if p["kind"] == "float-prefix":
        x = take(g.floats(width=p["width"]))
        if struct.pack(">d",x).hex() != p.get("skip_bits"):
            for part in p["suffix"]:
                take(compile_generator(part))
        return x
    if p["kind"] in ("sequence", "tuple", "branch", "sample", "affine", "constant"):
        return take(compile_generator(p))
    if p["kind"] == "streams":
        streams = [tc]
        for op, source, *bounds in p["steps"]:
            stream = streams[source]
            if op == "clone":
                streams.append(stream.clone())
            elif op == "int":
                lo, hi = bounds or (p["lo"], p["hi"])
                draws.append(stream.draw(g.integers(lo, hi)))
            elif op == "boolean":
                draws.append(stream.draw(g.booleans()))
            else:
                raise ValueError(op)
        return sum(draws)
    if p["kind"] == "boolean":
        return take(g.booleans())
    ints = g.integers(p["lo"], p["hi"])
    if p["kind"] == "integer":
        return take(ints)
    if p["kind"] in ("counted", "counted-sum"):
        n = take(ints)
        if p.get("sized"):
            ints = g.integers(0, p["hi"] // max(n, 1))
        total = 0
        for _ in range(n):
            total += take(ints)
        return total if p["kind"] == "counted-sum" else n
    if p["kind"] == "dependent":
        a, b = take(ints), take(ints)
        return take(g.integers(min(a, b), max(a, b)))
    if p["kind"] == "list":
        return sum(take(g.lists(ints, min_size=p["minimum"], max_size=p["maximum"])))
    raise ValueError(p)


def record(p, seed, blob=None, *, generator=None, budget=OPTIONS["test_cases"], phases=PHASES,
           fail_always=False):
    if p["kind"] == "tuple" and "fail_at" in p:
        # JSON transports tuple thresholds as arrays, including nested pairs.
        def bound(x):
            return tuple(map(bound, x)) if isinstance(x, (tuple, list)) else x
        p = {k: bound(x) if k in ("fail_at", "fail_through") else x for k, x in p.items()}
    trace = []
    errors = []
    final_blob = None

    def body(tc):
        # Observability arguments can round 64-bit ints. Keep actual Python values.
        event = dict(draws=[], verdict="interrupted", phase="unreported", choice_nodes=None)
        trace.append(event)
        if generator is None:
            value = draw(tc, p, event["draws"])
        else:
            value = tc.draw(generator)
            event["draws"].append(value)
        if (p.get("even_only") and value % 2) or (
            "multiple_of" in p and value % p["multiple_of"]
        ):
            event["verdict"] = "reject"
            tc.assume(False)
        if "fail_transform" in p:
            if p["kind"] not in ("float","float-prefix") or "fail_at" not in p:
                raise ValueError("expected a scalar float failure window")
            if p["fail_transform"] == "magnitude_bits":
                value = int.from_bytes(struct.pack(">d", value), "big") & ((1 << 63) - 1)
            else:
                value = {"negate": lambda x: -x, "abs": abs}[p["fail_transform"]](value)
        if fail_always or ("fail_at" in p and p["fail_at"] <= value <= p.get("fail_through", value)):
            event["verdict"] = "fail"
            raise Counterexample(event["draws"])
        event["verdict"] = "pass"

    def observe(o):
        nonlocal final_blob
        if not isinstance(o, h.TestCaseObservation):
            return
        event = trace[-1]
        expected = {"pass": "passed", "reject": "gave_up", "fail": "failed"}
        if event["phase"] != "unreported" or (
            event["verdict"] in expected and expected[event["verdict"]] != o.status
        ):
            errors.append((event, o.status))
        event["phase"] = o.metadata.phase or "final"
        event["choice_nodes"] = o.metadata.choice_nodes
        if o.metadata.choice_nodes is None and blob is None:
            errors.append("choice observation unavailable")
        if o.metadata.shrink is not None:
            event["accepted"] = o.metadata.shrink["accepted"]
        if o.metadata.reproduction_blob:
            final_blob = o.metadata.reproduction_blob

    result = {"status": "pass"}
    checks = [h.HealthCheck.filter_too_much] if p.get("suppress_filter") else []
    with h.observe(observe):
        try:
            h.run(body, **dict(OPTIONS, test_cases=budget), phases=phases, observability_phases=phases,
                  suppress_health_check=checks, seed=seed, backend=h.Backend.default, reproduce_blob=blob)
        except h.errors.FailedHealthCheck as failure:
            if failure.health_check != h.HealthCheck.filter_too_much:
                raise
            result = dict(status="health_check", check="filter_too_much")
        except h.errors.Unsatisfiable:
            result = dict(status="unsatisfiable")
        except Counterexample as failure:
            result = dict(status="fail", draws=failure.args[0], blob=final_blob)
    if errors or not trace:
        raise RuntimeError(errors or "empty trace")
    return dict(program=p, seed=seed, trace=trace, result=result)


def corpus(seeds=SEEDS):
    versions = (h.__version__, h._native.version())
    if versions != ("0.6.1", "0.53.8"):
        raise RuntimeError(f"unexpected frontend/core {versions}")
    settings = dict(OPTIONS, phases=[x.name for x in PHASES], backend="default")
    return dict(schema=2, hegeltest=versions[0], libhegel=versions[1], settings=settings,
                runs=[record(p, seed) for p in PROGRAMS for seed in seeds])


def encode(value):
    if type(value) is int and abs(value) >= 2**63:
        return ["integer", str(value)]
    if isinstance(value, (list, tuple)):
        return [encode(item) for item in value]
    if isinstance(value, dict):
        return {key: encode(item) for key, item in value.items()}
    return value


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--extra", type=Path, help="record additional seeds to a separate file")
    args = parser.parse_args()
    if args.extra and args.extra.resolve() == FILE.resolve():
        parser.error("use a separate file for the additional seeds")
    target = args.extra or FILE
    data = corpus(EXTRA_SEEDS if args.extra else SEEDS)
    encoded = (json.dumps(encode(data), sort_keys=True, indent=2, allow_nan=False) + "\n").encode()
    if args.check:
        if target.read_bytes() != encoded:
            raise SystemExit("Fixture drift detected. Inspect before regenerating.")
    else:
        target.write_bytes(encoded)
    print(len(data["runs"]), "runs,", sum(len(r["trace"]) for r in data["runs"]), "calls")


if __name__ == "__main__":
    main()
