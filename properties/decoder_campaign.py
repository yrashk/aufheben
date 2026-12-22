"""Exercise the v1 replay decoder independently from the canonical encoder."""
import argparse
import base64
from contextlib import ExitStack
import json
from pathlib import Path
import shlex
import subprocess
import zlib

from conformance import difference, request
from mixed_campaign import payload

PROGRAM = dict(kind="tuple", parts=[dict(kind="boolean")])


def record(value):
    return bytes([1, 0, 0, 0, 1, value])


def inputs(seed, count):
    from reference import g, h

    for x in range(256):
        yield "boolean-raw", b"\0"+record(x)
        yield "boolean-compressed", b"\1"+zlib.compress(record(x))
    cases = []

    def generate(tc):
        x = tc.draw(g.integers(0, 255))
        suffix = tc.draw(g.binary(min_size=1, max_size=40))
        cases.append((record(x), suffix))

    h.run(generate, seed=seed, test_cases=count, database=None)
    if len(cases) != count:
        raise RuntimeError("incomplete decoder campaign")
    for raw, extra in cases:
        packed = b"\1"+zlib.compress(raw)
        yield "raw-suffix", b"\0"+raw+extra
        yield "inner-suffix", b"\1"+zlib.compress(raw+extra)
        yield "outer-suffix", packed+extra
        yield "second-stream", packed+zlib.compress(record(0 if raw[-1] else 1))
    # No read beyond the declared list, but every declared record must decode.
    for bad in [record(1)[:-1], bytes([2, 0, 0, 0, 1, 1, 255, 1]),
                bytes([2, 0, 0, 0, 1, 0, 1])]:
        yield "invalid-choice", b"\0"+bad
        yield "invalid-choice", b"\1"+zlib.compress(bad)
    packed = b"\1"+zlib.compress(record(1))
    yield "truncated", packed[:-1]
    yield "checksum", packed[:-1]+bytes([packed[-1]^1])


def produce(seed, count):
    import reference as ref
    from mixed_campaign import reference
    versions = ref.corpus(seeds=())
    cases = []
    for kind, data in inputs(seed, count):
        blob = base64.b64encode(data).decode()
        try:
            event, _ = reference(dict(seed=0, program=PROGRAM), blob)
        except ref.h.InvalidArgument:
            value = None
        else:
            value = event["draws"][0][0]
            if type(value) is not bool:
                raise ValueError(event)
        cases.append(dict(kind=kind, blob=blob, value=value))
    return dict(hegeltest=versions["hegeltest"], libhegel=versions["libhegel"],
                seed=seed, cases=cases)


def check(worker, case):
    reply = request(worker, dict(op="replay", program=PROGRAM, blob=case["blob"]))
    x = case["value"]
    if x is None:
        if "error" not in reply or "event" in reply:
            return "accepted invalid data"
        return
    node = dict(type="boolean", value=x, constraints=dict(p=0.5), was_forced=False)
    event = dict(phase="final", verdict="fail", draws=[[x]], choice_nodes=[node])
    if diff := difference(event, reply.get("event")):
        return reply.get("error", diff)
    if payload(reply["blob"]) != record(int(x)):
        return "noncanonical output"


def main(produce=produce, check=check, description=__doc__):
    parser = argparse.ArgumentParser(description=description)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--offline", type=Path)
    mode.add_argument("--seed", type=int)
    parser.add_argument("--cases", type=int, default=32)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--worker", action="append", default=[])
    args = parser.parse_args()
    if args.offline and (not args.worker or args.out):
        parser.error("offline mode requires workers and cannot overwrite the oracle")
    if not args.worker and not args.out:
        parser.error("supply a worker or output path")
    report = json.loads(args.offline.read_text()) if args.offline else produce(args.seed, args.cases)
    if args.out:
        args.out.write_text(json.dumps(report, indent=2)+"\n")
    failures = {}
    with ExitStack() as stack:
        for command in args.worker:
            worker = stack.enter_context(subprocess.Popen(shlex.split(command), text=True,
                                         stdin=subprocess.PIPE, stdout=subprocess.PIPE))
            for case in report["cases"]:
                if error := check(worker, case):
                    key = (command, case["kind"])
                    if key not in failures:
                        print(command, case, error, flush=True)
                    failures[key] = failures.get(key, 0)+1
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(command)
    print(len(report["cases"]), "cases,", len(args.worker), "workers,",
          sum(failures.values()), "differences")
    return bool(failures)


if __name__ == "__main__":
    raise SystemExit(main())
