"""Compare both generated and reduced report cases across native workers."""
import argparse
from contextlib import ExitStack
import hashlib
import json
from pathlib import Path
import shlex
import subprocess
import zlib

from conformance import compare, difference, request
from counted_replay import oracle_check
from mixed_campaign import payload as tape_payload
from differential import h, oracle, ref


def cases(report, families):
    if "examples" in report:
        for example in report["examples"]:
            case = example["case"]
            if not families or case["program"]["kind"] in families:
                yield "witness", case
        return
    if "inputs" in report and "workers" in report and "batches" not in report:
        # A matrix keeps its family label alongside each request.
        # Strip only that label and preserve the original generation budget.
        for row in report["inputs"]:
            if not families or row["family"] in families:
                yield "generated", {k: v for k, v in row.items() if k != "family"}
        return
    for batch in report["batches"]:
        if families and batch["family"] not in families:
            continue
        for finding in batch["findings"]:
            yield "reduced", finding["reduced"]
        for case in batch["inputs"]:
            yield "generated", case


def restore_seed(case):
    """Matrix inputs may already use the wire encoding for unsigned seeds."""
    seed = case["seed"]
    if isinstance(seed, list) and len(seed) == 2 and seed[0] == "integer":
        number = int(seed[1])
        if ref.encode(number) != seed:
            raise ValueError("invalid encoded seed")
        return dict(case, seed=number)
    return case


def replay_difference(expected, response, *, exact_blob=False):
    """An independent callback must consume the same choice tape."""
    if "error" in response:
        return dict(category="replay:error", error=response["error"])
    diff = difference(expected["trace"][-1], response.get("event"))
    if diff:
        field, rust, candidate = diff
        return dict(category="replay:event", field=field, rust=rust, candidate=candidate)
    try:
        actual = tape_payload(response["blob"])
    except (ValueError, KeyError, TypeError, IndexError, zlib.error):
        return dict(category="replay:invalid-blob")
    if actual != tape_payload(expected["result"]["blob"]):
        return dict(category="replay:tape", candidate=response["blob"])
    if exact_blob and response["blob"] != expected["result"]["blob"]:
        return dict(category="replay:envelope", rust=expected["result"]["blob"],
                    candidate=response["blob"])


def replay_program(program):
    # Generation settings are not part of the recorded packet.
    if program["kind"] == "counted-sum":
        return {k: v for k, v in program.items() if k != "shrink"}
    return program


def changed_predicate(case, result):
    program = replay_program(case["program"])
    draws = result["draws"]
    if program["kind"] == "counted-sum":
        target = sum(draws[1:]) + 1
        edited = dict(program, fail_at=target, fail_through=target)
    elif program["kind"] == "dependent":
        # A dependent failure is decided by the third value, not either endpoint.
        target = draws[2] + 1
        edited = dict(program, fail_at=target, fail_through=target)
    elif program["kind"] == "list":
        # Lists fail at a lower threshold. Keep the same tape and raise
        # that threshold beyond the actual sum, including for fixed pairs.
        edited = dict(program, fail_at=sum(draws[0])+1)
        edited.pop("fail_through", None)
    else:
        value = sum(draws) if program["kind"] == "streams" else draws[0]
        target = value-1 if value > 0 else value+1
        edited = dict(program, fail_at=target, fail_through=target)
    if program["kind"] in ("counted", "counted-sum", "streams", "list", "integer", "affine", "dependent"):
        oracle_check(edited, case["seed"], result["blob"], None)
    return dict(op="replay", blob=result["blob"], program=ref.encode(edited))


def above_window(case, result):
    """Keep a positive list sum above a closed failure interval on the same tape."""
    total = sum(result["draws"][0])
    edited = dict(case["program"], fail_at=0, fail_through=total-1)
    oracle_check(edited, case["seed"], result["blob"], None)
    return dict(op="replay", blob=result["blob"], program=ref.encode(edited))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", nargs="+", type=Path)
    parser.add_argument("--family", action="append")
    parser.add_argument("--reduced-only", action="store_true",
                        help="run only the reduced cases saved by differential campaigns")
    parser.add_argument("--worker", action="append", required=True, help="quoted command, repeatable")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--replay-only", action="store_true",
                      help="skip native generation and require exact replay events, including changed predicates")
    mode.add_argument("--replay", action="store_true",
                        help="also replay every oracle failure and compare the consumed tape")
    parser.add_argument("--check-fixed", action="store_true",
                        help="replay scalar, list, counted and cloned failures with a changed predicate that passes")
    parser.add_argument("--check-upper", action="store_true",
                        help="also move a bounded list failure interval below the recorded sum")
    parser.add_argument("--exact-blob", action="store_true",
                        help="also require the reference envelope, including compression bytes")
    parser.add_argument("--record", type=Path, help="save a successful full strict replay comparison")
    parser.add_argument("--ids", nargs="+", help="worker identifiers in command order")
    args = parser.parse_args()
    if args.record:
        if not (args.replay_only and args.check_fixed) or args.family or args.reduced_only:
            parser.error("--record requires --replay-only --check-fixed without input filters")
        if not args.ids or len(args.ids) != len(args.worker) or len(set(args.ids)) != len(args.ids):
            parser.error("supply one distinct ID per worker")
        if len({p.name for p in args.reports}) != len(args.reports) or any(
                p.resolve() == args.record.resolve() for p in args.reports):
            parser.error("input names must be unique and output must be separate")
        revision = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    elif args.ids:
        parser.error("--ids requires --record")
    args.replay = args.replay or args.replay_only
    if args.exact_blob and not args.replay:
        parser.error("--exact-blob requires --replay or --replay-only")
    if args.check_fixed and not args.replay:
        parser.error("--check-fixed requires --replay or --replay-only")
    if args.check_upper and not args.check_fixed:
        parser.error("--check-upper requires --check-fixed")
    versions = h.__version__, h._native.version()
    if versions != ("0.6.1", "0.53.8"):
        parser.error("wrong oracle versions")
    inputs, sources = [], {}
    for path in args.reports:
        raw = path.read_bytes()
        sources[path.name] = hashlib.sha256(raw).hexdigest()
        report = json.loads(raw)
        if (report["hegeltest"], report["libhegel"]) != versions:
            parser.error(f"{path} uses a different oracle")
        inputs.extend((origin, restore_seed(case)) for origin, case in cases(report, args.family)
                      if not args.reduced_only or origin == "reduced")
    if not inputs:
        parser.error("no selected inputs")
    failures = replays = controls = upper_controls = 0
    with ExitStack() as stack:
        workers = []
        for command in args.worker:
            worker = stack.enter_context(subprocess.Popen(
                shlex.split(command), stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True))
            workers.append((command, worker))
        for origin, case in inputs:
            budget = case.get("budget", ref.OPTIONS["test_cases"])
            run = oracle.record(case["program"], case["seed"], budget)
            expected = ref.encode(dict(trace=run["trace"], result=run["result"]))
            payload = ref.encode(dict(case, budget=budget))
            replay = args.replay and expected["result"]["status"] == "fail"
            if replay:
                replays += 1
            repairs = []
            if replay and args.check_fixed and case["program"]["kind"] in ("integer", "affine", "counted", "counted-sum", "streams", "list", "dependent"):
                repairs.append(changed_predicate(case, run["result"]))
                if (args.check_upper and case["program"]["kind"] == "list" and "fail_through" in case["program"]
                        and case["program"]["fail_at"] > 0):
                    repairs.append(above_window(case, run["result"]))
                    upper_controls += 1
                controls += 1
            for command, worker in workers:
                diff = None if args.replay_only else compare(expected, request(worker, payload))
                if diff:
                    print(json.dumps(dict(worker=command, origin=origin, case=case, difference=diff)),
                          flush=True)
                    failures += 1
                if replay:
                    req = dict(op="replay", program=replay_program(payload["program"]), blob=expected["result"]["blob"])
                    diff = replay_difference(expected, request(worker, req), exact_blob=args.exact_blob)
                    if diff:
                        print(json.dumps(dict(worker=command, origin=origin, case=req, difference=diff)),
                              flush=True)
                        failures += 1
                    for fixed in repairs:
                        response = request(worker, fixed)
                        # Require the same consumed tape even when the predicate now passes.
                        passing = dict(expected, trace=[dict(expected["trace"][-1], verdict="pass")])
                        invalid = replay_difference(passing, response, exact_blob=args.exact_blob)
                        if invalid:
                            print(json.dumps(dict(worker=command, origin=origin, case=fixed,
                                                  difference=dict(category="replay:fixed", actual=response))),
                                  flush=True)
                            failures += 1
        for command, worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(f"worker failed: {command}")
    if args.replay:
        if not replays:
            parser.error("no failing inputs to replay")
        print(f"{replays} independent replays per worker")
    if args.check_fixed:
        if not controls:
            parser.error("no eligible failures for changed-predicate controls")
        print(f"{controls} changed predicates per worker")
        if args.check_upper and not upper_controls:
            parser.error("no bounded list failures for upper-bound controls")
        if upper_controls:
            print(f"{upper_controls} additional upper-bound controls per worker")
    if args.replay_only:
        if args.record and failures == 0:
            counts = dict(replays=replays, changed=controls, skipped=len(inputs)-replays)
            if upper_controls:
                counts["above_window"] = upper_controls
            report = dict(revision=revision, hegeltest=versions[0], libhegel=versions[1],
                          sources=sources, workers=dict.fromkeys(args.ids, counts))
            if args.exact_blob:
                report["exact_blob"] = True
            args.record.write_text(json.dumps(report, sort_keys=True, indent=2) + "\n")
        print(f"Replay only, {len(inputs)-replays} nonfailures skipped, {len(workers)} workers, "
              f"{failures} differences")
        return int(bool(failures))
    reduced = sum(origin == "reduced" for origin, _ in inputs)
    witnesses = sum(origin == "witness" for origin, _ in inputs)
    label = f"{witnesses} witnesses, " if witnesses else ""
    print(f"{len(inputs)-reduced-witnesses} generated, {reduced} reduced, {label}{len(workers)} workers, "
          f"{failures} differences")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
