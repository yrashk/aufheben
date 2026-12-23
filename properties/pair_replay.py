"""Replay fixed-pair failures with shorter and longer callbacks (F60–F61)."""
import argparse
from contextlib import ExitStack
import json
from pathlib import Path
import shlex
import subprocess

from conformance import difference, request
from mixed_campaign import payload


def variants(p, xs):
    # A shorter callback can still fail. A longer one exhausts the tape.
    for n in (2, 1, 0):
        yield dict(p, minimum=n, maximum=n, fail_at=sum(xs[:n])), xs[:n]
    yield dict(p, minimum=3, maximum=3), None
    yield dict(p, fail_at=sum(xs)+1), None
    yield dict(p, hi=max(xs)-1), None


def body(xs):
    raw = bytearray(len(xs).to_bytes(4, "little"))
    for x in xs:
        n = (x if x >= 0 else ~x).bit_length()//8 + 1
        raw.extend([0, 10])
        raw.extend(n.to_bytes(4, "little"))
        raw.extend(x.to_bytes(n, "little", signed=True))
    return bytes(raw)


def check(worker, p, blob, xs, *, passing=None):
    result = request(worker, dict(op="replay", program=p, blob=blob))
    verdict = "fail"
    if xs is None:
        if "error" in result:
            return
        # A repaired predicate may return a full pass event. A longer
        # program or a violated bound must still refuse the tape.
        if passing is None:
            raise ValueError(("incompatible replay accepted", p, blob, result))
        xs, verdict = passing, "pass"
    nodes = [dict(type="integer", value=x, was_forced=False,
                  constraints=dict(min_value=0, max_value=p["hi"], weights=None,
                                   shrink_towards=0)) for x in xs]
    expected = dict(draws=[xs], phase="final", verdict=verdict, choice_nodes=nodes)
    diff = difference(expected, result.get("event"))
    if diff or payload(result["blob"]) != body(xs):
        raise ValueError(("wrong consumed choices", p, blob, diff, result))


def main():
    import oracle
    import reference as ref
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--family", action="append", help="select pair batches in mixed reports")
    parser.add_argument("--worker", action="append", required=True)
    args = parser.parse_args()
    source = json.loads(args.report.read_text())
    ref.corpus(seeds=())
    if (source["hegeltest"], source["libhegel"]) != ("0.6.1", "0.53.8"):
        parser.error("wrong oracle version")
    if args.family:
        missing = set(args.family) - {batch["family"] for batch in source["batches"]}
        if missing:
            parser.error(f"unknown report families: {sorted(missing)}")
    failures = 0
    with ExitStack() as stack:
        workers = [stack.enter_context(subprocess.Popen(shlex.split(cmd), text=True,
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE)) for cmd in args.worker]
        for batch in source["batches"]:
            if args.family and batch["family"] not in args.family:
                continue
            for case in batch["inputs"]:
                p, seed = case["program"], case["seed"]
                if not (p["kind"] == "list" and p["minimum"] == p["maximum"] == 2
                        and p["lo"] == 0 and p.get("fail_at", 0) > 0):
                    parser.error("expected positive sum thresholds on fixed pairs")
                result = oracle.record(p, seed, case["budget"])["result"]
                if result["status"] != "fail":
                    continue
                blob = result["blob"]
                xs, = result["draws"]
                for spec, expected in variants(p, xs):
                    # The original frontend exposes callback draws but no
                    # choice observation on reproduction. Check the consumed
                    # bytes independently in the portable adapters.
                    if expected is not None or not failures:
                        try:
                            replayed = ref.record(spec, seed, blob)["result"]
                        except ref.h.DidNotReproduce:
                            if expected is not None:
                                raise
                        else:
                            if expected is None or replayed.get("draws") != [expected]:
                                raise ValueError(("oracle replay", spec, blob, replayed))
                    for worker in workers:
                        check(worker, spec, blob, expected, passing=xs if spec == dict(p, fail_at=sum(xs)+1) else None)
                failures += 1
        for worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError("worker failed")
    if not failures:
        raise RuntimeError("no failing examples")
    print(f"{failures} failures, {3*failures} reproductions and {3*failures} negative controls per worker, {len(workers)} workers")


if __name__ == "__main__":
    main()
