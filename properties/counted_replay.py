"""Replay counted failures against edited counts, bounds and predicates."""
import argparse
import base64
from collections import Counter
from contextlib import ExitStack, redirect_stderr
from io import StringIO
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from conformance import compare, difference, request
from mixed_campaign import payload
from pair_replay import body


def generate(seed, count, shrink=False):
    import reference as ref
    h, g = ref.h, ref.g
    corpus = ref.corpus(seeds=())
    runs = []

    def prop(tc):
        hi = tc.draw(g.integers(2, 10 if shrink else 32))
        p = dict(kind="counted", lo=0, hi=hi, sized=tc.draw(g.booleans()), fail_at=0)
        inner = tc.draw(g.integers(0, 2**64-1)) ^ seed
        if shrink:
            p["fail_at"] = tc.draw(g.integers(1, hi//2))
            run = ref.record(p, inner, budget=32)
            tc.assume(run["result"]["status"] == "fail")
        else:
            # Keep the initial random count and its non-minimized suffix.
            run = ref.record(p, inner, budget=1, phases=(h.Phase.generate,))
        event = run["trace"][-1]
        xs = event["draws"]
        blob = run["result"]["blob"]
        if difference(expected(p, xs), event) or payload(blob) != body(xs):
            raise ValueError(("generated trace", p, inner, event))
        item = dict(program=p, seed=inner, draws=xs, blob=blob)
        if shrink:
            item.update(first=next(e["draws"] for e in run["trace"] if e["verdict"] == "fail"),
                        callbacks=len(run["trace"]), accepted=sum(bool(e.get("accepted")) for e in run["trace"]))
        runs.append(item)

    h.run(prop, seed=seed, database=None, test_cases=count, phases=[h.Phase.generate])
    return dict(hegeltest=corpus["hegeltest"], libhegel=corpus["libhegel"],
                seed=seed, budget=32 if shrink else 1, shrink=shrink, runs=runs)


def expected(p, xs):
    n = xs[0]
    if len(xs) != n+1:
        raise ValueError(("invalid counted sequence", p, xs))
    return dict(phase="final", verdict="fail", draws=xs, choice_nodes=expected_nodes(p, xs))


def expected_nodes(p, draws):
    """Reconstruct each bound from the callback values, including partial suffixes."""
    n = draws[0]
    limit = p["hi"] // max(1, n) if p.get("sized") else p["hi"]
    nodes = []
    for i, x in enumerate(draws):
        lo = 0 if i and p.get("sized") else p["lo"]
        hi = limit if i else p["hi"]
        if type(x) is not int or not lo <= x <= hi:
            raise ValueError(("invalid count or element", p, draws))
        nodes.append(dict(type="integer", value=x, was_forced=False,
                          constraints=dict(min_value=lo, max_value=hi,
                                           weights=None, shrink_towards=0)))
    return nodes


def raw(xs):
    return base64.b64encode(b"\0" + body(xs)).decode()


def validate_history(p, run):
    """Check counted semantics independently of reference and candidate equality."""
    for event in run["trace"]:
        n, *xs = event["draws"]
        if len(xs) > n:
            raise ValueError(("invalid count or element", p, event))
        value = sum(xs) if p["kind"] == "counted-sum" else n
        verdict = "pass"
        if len(xs) < n:
            verdict = "interrupted"
        elif value % p.get("multiple_of", 1) or (p.get("even_only") and value % 2):
            verdict = "reject"
        elif "fail_at" in p and p["fail_at"] <= value <= p.get("fail_through", value):
            verdict = "fail"
        if event["verdict"] != verdict or (event.get("accepted") and verdict != "fail"):
            raise ValueError(("incorrect counted verdict", p, event))
    result = run["result"]
    if result["status"] == "fail":
        xs = result["draws"]
        final = run["trace"][-1]
        if final["phase"] != "final" or final["verdict"] != "fail" or final["draws"] != xs:
            raise ValueError(("invalid final failure", p, final, result))
        if payload(result["blob"]) != body(xs):
            raise ValueError(("stale counted blob", p, result))
    elif any(e["verdict"] == "fail" for e in run["trace"]):
        raise ValueError(("lost counted failure", p, result))
    for event in run["trace"]:
        nodes = expected_nodes(p, event["draws"])
        if event["phase"] == "unreported":
            nodes = None
        diff = difference(nodes, event["choice_nodes"])
        if diff:
            raise ValueError(("wrong counted choice", diff, p, event))
        if (event["phase"] == "shrink") != ("accepted" in event) or (
                "accepted" in event and type(event["accepted"]) is not bool):
            raise ValueError(("invalid acceptance marker", p, event))

    # A count-only predicate has a computable minimum even if a cached
    # proposal means the trace never marks the final tape as accepted.
    if p["kind"] == "counted" and result["status"] == "fail" and p["lo"] == 0 and any(
            e["phase"] == "shrink" for e in run["trace"]):
        lower = max(0, p["fail_at"])
        divisor = p.get("multiple_of", 1)
        if p.get("even_only") and divisor % 2:
            divisor *= 2
        minimum = lower + (-lower) % divisor
        if result["draws"] != [minimum] + [0] * minimum:
            raise ValueError(("nonminimal counted failure", p, result))


def variants(run):
    p, xs, blob = run["program"], run["draws"], run["blob"]
    n = xs[0]
    yield "original", p, blob, xs
    yield "wider", dict(p, hi=p["hi"]+1), blob, xs
    yield "fixed", dict(p, fail_at=n+1), blob, None
    yield "removed", {k: v for k, v in p.items() if k != "fail_at"}, blob, None
    yield "truncated", p, raw(xs[:-1]), None
    wrong = len(xs).to_bytes(4, "little") + b"\x01\x00" + body(xs[1:])[4:]
    yield "wrong-count-type", p, base64.b64encode(b"\0"+wrong).decode(), None
    if n:
        # The count stays put. A lower upper threshold turns the failure
        # into a pass, while an invalid last draw must stop replay.
        yield "fixed-upper", dict(p, fail_at=0, fail_through=n-1), blob, None
        limit = p["hi"] // n if p["sized"] else p["hi"]
        yield "last-bound", p, raw(xs[:-1] + [limit]), xs[:-1] + [limit]
        yield "last-outside", p, raw(xs[:-1] + [limit+1]), None
        wrong = body(xs[:-1])
        wrong = len(xs).to_bytes(4, "little") + wrong[4:] + b"\x01\x00"
        yield "wrong-element-type", p, base64.b64encode(b"\0"+wrong).decode(), None
        yield "filtered", dict(p, multiple_of=n+1), blob, None
        yield "shorter", dict(p, fail_at=0), raw([n-1]+xs[1:]), [n-1]+xs[1:n]
        yield "count-outside", dict(p, hi=n-1), blob, None
    if n < p["hi"]:
        yield "longer", p, raw([n+1]+xs[1:]), None
    # Keep the suffix long enough for either count. Changing only the
    # first choice now invalidates a previously legal element.
    if p["sized"]:
        hi = p["hi"]
        yield "one", dict(p, fail_at=0), raw([1, hi, 0]), [1, hi]
        yield "narrowed", dict(p, fail_at=0), raw([2, hi, 0]), None


def oracle_check(p, seed, blob, xs):
    import reference as ref
    with redirect_stderr(StringIO()):
        try:
            run = ref.record(p, seed, blob)
        except ref.h.DidNotReproduce:
            if xs is not None:
                raise
        else:
            if xs is None or len(run["trace"]) != 1 or run["result"].get("draws") != xs:
                raise ValueError(("oracle", p, blob, xs, run))


def check(response, p, xs, *, passing=False):
    if xs is None:
        if not isinstance(response.get("error"), str) or not response["error"]:
            raise ValueError(("accepted incompatible tape", response))
        return
    event = expected(p, xs)
    if passing:
        event["verdict"] = "pass"
    diff = difference(event, response.get("event"))
    if diff or payload(response["blob"]) != body(xs):
        raise ValueError(("incorrect event or consumed tape", diff, response))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--seed", type=int, help="generate a new report")
    parser.add_argument("--cases", type=int, default=96)
    parser.add_argument("--shrink", action="store_true", help="generate with positive thresholds and shrinking")
    histories = parser.add_mutually_exclusive_group()
    histories.add_argument("--all-histories", action="store_true",
                           help="compare every saved failure history with the live oracle")
    histories.add_argument("--history-minimum", type=int,
                           help="also compare full live histories for this failure threshold")
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--worker", action="append", required=True)
    parser.add_argument("--record", type=Path, help="save a successful live comparison and input digests")
    parser.add_argument("--ids", nargs="+", help="worker IDs in command order for --record")
    args = parser.parse_args()
    regression = Path(__file__).with_name("reports") / "removed-predicate-before.json"
    if args.record:
        if args.offline:
            parser.error("recording requires the live oracle")
        if not args.ids or len(set(args.ids)) != len(args.worker) or len(args.ids) != len(args.worker):
            parser.error("supply one distinct ID per worker")
        if (args.report.name == regression.name or
                args.record.resolve() in (args.report.resolve(), regression.resolve())):
            parser.error("use different files for the report, regression and results")
        revision = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    elif args.ids:
        parser.error("--ids requires --record")
    if args.shrink and args.seed is None:
        parser.error("--shrink needs --seed")
    if args.seed is not None:
        if args.offline:
            parser.error("generation needs the oracle")
        data = generate(args.seed, args.cases, args.shrink)
        args.report.write_text(json.dumps(data, indent=2)+"\n")
    inputs = {p: p.read_bytes() for p in (args.report, regression)}
    data = json.loads(inputs[args.report])
    if (data["hegeltest"], data["libhegel"]) != ("0.6.1", "0.53.8"):
        parser.error("wrong oracle version")
    check_history = args.all_histories or args.history_minimum is not None
    if check_history and (args.offline or not data.get("shrink")):
        parser.error("history checks need a shrunk report and a live oracle")
    if not args.offline:
        import reference as ref
        ref.corpus(seeds=())
    counts = Counter()
    with ExitStack() as stack:
        workers = [stack.enter_context(subprocess.Popen(shlex.split(cmd), text=True,
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE)) for cmd in args.worker]
        # F111: the tuple-only replay rule once masked removed predicates.
        for item in json.loads(inputs[regression])["cases"]:
            req = item["request"]
            if not args.offline:
                oracle_check(req["program"], 0, req["blob"], None)
            for worker in workers:
                try:
                    check(request(worker, req), req["program"], None)
                except ValueError as e:
                    raise ValueError((worker.args, "removed predicate", req)) from e
            counts["removed-regression"] += 1
        for i, run in enumerate(data["runs"]):
            p = run["program"]
            if args.all_histories or (check_history and p["fail_at"] == args.history_minimum):
                case = dict(program=p, seed=run["seed"], budget=data["budget"])
                live = ref.record(p, run["seed"], budget=data["budget"])
                validate_history(p, live)
                trace = live["trace"]
                summary = dict(first=next(e["draws"] for e in trace if e["verdict"] == "fail"),
                               callbacks=len(trace), accepted=sum(bool(e.get("accepted")) for e in trace),
                               draws=live["result"]["draws"], blob=live["result"]["blob"])
                if any(run[key] != value for key, value in summary.items()):
                    raise ValueError(("oracle history changed", i, run, summary))
                for worker in workers:
                    diff = compare(ref.encode(live), request(worker, ref.encode(case)))
                    if diff:
                        raise ValueError((worker.args, i, case, diff))
                counts["history"] += 1
            for label, p, blob, xs in variants(run):
                if not args.offline:
                    oracle_check(p, run["seed"], blob, xs)
                checked = {blob}
                for worker in workers:
                    response = request(worker, dict(op="replay", program=p, blob=blob))
                    try:
                        # A changed threshold completes the original callback.
                        # Missing predicates and incompatible tapes remain errors.
                        passing = label in ("fixed", "fixed-upper")
                        check(response, p, run["draws"] if passing else xs, passing=passing)
                        if not args.offline and xs is not None and response["blob"] not in checked:
                            oracle_check(p, run["seed"], response["blob"], xs)
                            checked.add(response["blob"])
                    except ValueError as e:
                        raise ValueError((worker.args, i, label, p, blob, xs)) from e
                counts[label] += 1
        for worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(worker.args)
    if check_history and not counts["history"]:
        parser.error("no runs for requested threshold")
    if not all(counts[k] for k in ("original", "shorter", "longer", "narrowed")):
        parser.error("insufficient count coverage")
    if args.record:
        sources = {path.name: hashlib.sha256(content).hexdigest() for path, content in inputs.items()}
        evidence = dict(revision=revision, hegeltest=data["hegeltest"], libhegel=data["libhegel"],
                        sources=sources, workers={key: dict(counts) for key in args.ids})
        args.record.write_text(json.dumps(evidence, indent=2, sort_keys=True) + "\n")
    print(f"{dict(counts)} per worker, {len(workers)} workers")


if __name__ == "__main__":
    main()
